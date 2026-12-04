# Detailed Design Document: Core Class Enhancements (#6)

## 1. Document Overview & Metadata

| Attribute                     | Details                                                                                                          |
| :---------------------------- | :--------------------------------------------------------------------------------------------------------------- |
| **Feature Name**              | `Core Class Enhancements (#6)`                                                                                   |
| **Functional Spec Reference** | [`docs/specs/core-class-enhancements.md`](../specs/core-class-enhancements.md)                                   |
| **Architect Blueprint**       | [`docs/architecture/core-class-enhancements-blueprint.md`](../architecture/core-class-enhancements-blueprint.md) |
| **Author**                    | Salesforce Developer Subagent (`sfdc-dev`)                                                                       |
| **Salesforce API Version**    | `67.0`                                                                                                           |
| **Status**                    | `Implemented`                                                                                                    |

### 1.1 Executive Summary

This enhancement extends the three foundational Apex framework classes (`SObjectUnitOfWork`, `SOQLBuilder`, and `SObjectSelector`) while preserving 100% backward compatibility and `inherited sharing` semantics:

- **`SObjectUnitOfWork`**: Adds External ID upserts (`registerUpsert`), post-DML Platform Event publishing (`registerPublish`), and post-DML email sending (`registerEmail`) guarded by the `Savepoint` transaction boundary in `commitWork()`, plus `clear()` resets for all new queues.
- **`SOQLBuilder`**: Adds pessimistic row locking (`forUpdate()`) and count execution (`executeCount()` / `buildCountQuery()`) with bind variable and `AccessLevel` propagation.
- **`SObjectSelector`**: Adds `selectMapById(Set<Id>)` with a zero-SOQL guard for `null` or empty ID sets.

---

## 2. Solution Architecture & Data Flow

### 2.1 Component Architecture Diagram

```mermaid
sequenceDiagram
    actor Caller as Service / Domain Layer
    participant Selector as SObjectSelector
    participant Builder as SOQLBuilder
    participant UoW as SObjectUnitOfWork
    participant DB as Salesforce Database
    participant Bus as EventBus & Messaging

    Caller->>Selector: selectMapById(ids)
    Selector->>Builder: newQueryBuilder().whereCondition('Id IN :ids').bind('ids', ids)
    Builder->>DB: Database.queryWithBinds(..., AccessLevel)
    DB-->>Selector: List<SObject>
    Selector-->>Caller: Map<Id, SObject>

    Caller->>Builder: forUpdate() / executeCount()
    Builder->>DB: Database.countQueryWithBinds(...) / SELECT ... FOR UPDATE
    DB-->>Caller: Integer count / Locked List<SObject>

    Caller->>UoW: registerNew / registerUpsert / registerDirty / registerDelete
    Caller->>UoW: registerPublish(event) / registerEmail(mail)
    Caller->>UoW: commitWork()
    UoW->>DB: Savepoint -> insert -> upsert -> update -> delete
    alt DML Succeeds
        UoW->>Bus: EventBus.publish(publishList)
        UoW->>Bus: Messaging.sendEmail(emailList, false)
    else DML Fails
        UoW->>DB: Database.rollback(sp)
        UoW-->>Caller: Re-throw Exception (0 events, 0 emails)
    end
```

---

## 3. Data Model & Schema Design

### 3.1 Standard & Custom Objects

No new custom objects or fields are introduced by this framework enhancement. The enhancements operate generically on any `SObject` (e.g., `Account`, `Contact`) and any Platform Event (`*__e`).

| Object API Name | Type (Standard / Custom) | Sharing Model (OWD)                               | Purpose in Solution                                                           |
| :-------------- | :----------------------- | :------------------------------------------------ | :---------------------------------------------------------------------------- |
| Any `SObject`   | Standard / Custom        | Inherited from caller (`inherited sharing`)       | Target records for `SObjectUnitOfWork`, `SOQLBuilder`, and `SObjectSelector`. |
| Any `*__e`      | Platform Event           | Publish behavior controlled by `EventBus.publish` | Post-commit event notifications registered via `registerPublish`.             |

---

## 4. Backend Design (Apex & Automation)

### 4.1 Apex Classes & Methods

| Class Name          | Sharing Declaration                 | Method Signature                                                                         | Annotations | Description                                                                                                                                                     |
| :------------------ | :---------------------------------- | :--------------------------------------------------------------------------------------- | :---------- | :-------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `SObjectUnitOfWork` | `public inherited sharing`          | `public void registerUpsert(SObject record, Schema.SObjectField externalIdField)`        | —           | Registers a single record for External ID upsert after validating SObjectType and field key eligibility.                                                        |
| `SObjectUnitOfWork` | `public inherited sharing`          | `public void registerUpsert(List<SObject> records, Schema.SObjectField externalIdField)` | —           | Bulk overload delegating to `registerUpsert(SObject, Schema.SObjectField)`.                                                                                     |
| `SObjectUnitOfWork` | `public inherited sharing`          | `public void registerPublish(SObject platformEvent)`                                     | —           | Registers a `*__e` Platform Event for post-DML publishing.                                                                                                      |
| `SObjectUnitOfWork` | `public inherited sharing`          | `public void registerPublish(List<SObject> platformEvents)`                              | —           | Bulk overload delegating to `registerPublish(SObject)`.                                                                                                         |
| `SObjectUnitOfWork` | `public inherited sharing`          | `public void registerEmail(Messaging.SingleEmailMessage email)`                          | —           | Registers an email message for post-DML dispatch.                                                                                                               |
| `SObjectUnitOfWork` | `public inherited sharing`          | `public void registerEmail(List<Messaging.SingleEmailMessage> emails)`                   | —           | Bulk overload delegating to `registerEmail(Messaging.SingleEmailMessage)`.                                                                                      |
| `SObjectUnitOfWork` | `public inherited sharing`          | `public void clear()`                                                                    | —           | Clears `newRecordsListMap`, `dirtyRecordsMapMap`, `deletedRecordsMapMap`, `upsertRecordsMap`, `relationshipsMap`, `publishList`, and `emailList`.               |
| `SObjectUnitOfWork` | `public inherited sharing`          | `public void commitWork()`                                                               | —           | Executes `insert` -> `upsert` -> `update` (dependency order), `delete` (reverse order), then `EventBus.publish` and `Messaging.sendEmail` inside a `Savepoint`. |
| `SOQLBuilder`       | `public inherited sharing`          | `public SOQLBuilder forUpdate()`                                                         | —           | Sets `isForUpdate = true` so `build()` appends `FOR UPDATE` after `OFFSET`.                                                                                     |
| `SOQLBuilder`       | `public inherited sharing`          | `public Integer executeCount()`                                                          | —           | Executes `SELECT COUNT()` via `Database.countQuery` or `Database.countQueryWithBinds` respecting `isUserMode` and `isSecurityEnforced`.                         |
| `SObjectSelector`   | `public inherited sharing abstract` | `public Map<Id, SObject> selectMapById(Set<Id> ids)`                                     | —           | Returns `Map<Id, SObject>` keyed by `Id`, or an empty map with 0 SOQL queries if `ids` is `null` or empty.                                                      |

### 4.2 SOQL Queries, Selective Filtering & Indexing

- **`SOQLBuilder.build()` with `forUpdate()`**: Appends `FOR UPDATE` at the end of the generated SOQL string (after `OFFSET`).
- **`SOQLBuilder.buildCountQuery()`**: Generates `SELECT COUNT() FROM <SObject>` with `WHERE` conditions and optional `WITH SECURITY_ENFORCED` (when `isSecurityEnforced && !isUserMode`), intentionally omitting `selectFields`, `ORDER BY`, `LIMIT`, `OFFSET`, and `FOR UPDATE`.
- **`SObjectSelector.selectMapById(Set<Id> ids)`**: Short-circuits on `null` or empty `Set<Id>` (0 SOQL queries) and otherwise delegates to `selectById(ids)` (`WHERE Id IN :ids` with bind variable).

### 4.3 Governor Limits & Bulkification Analysis

| Resource / Limit           | Governor Limit (Synchronous) | Solution Usage                                              | Mitigation Strategy                                                                 |
| :------------------------- | :--------------------------- | :---------------------------------------------------------- | :---------------------------------------------------------------------------------- |
| **SOQL Queries**           | 100                          | 1 per `executeCount()` / `selectMapById()` call             | Zero-SOQL guard for `null`/empty `Set<Id>` in `selectMapById()`.                    |
| **DML Statements**         | 150                          | 1 per SObjectType & External ID field in `upsertRecordsMap` | Records grouped by `(SObjectType, Schema.SObjectField)` for bulk `Database.upsert`. |
| **Email Invocations**      | 10                           | 1 per `commitWork()` when `emailList` is non-empty          | Single bulkified `Messaging.sendEmail(this.emailList, false)` call post-DML.        |
| **Platform Event Publish** | 150 DML-equivalent calls     | 1 per `commitWork()` when `publishList` is non-empty        | Single bulkified `EventBus.publish(this.publishList)` call post-DML.                |

### 4.4 Error & Exception Handling

- **`SObjectUnitOfWork`**: Throws `UnitOfWorkException` for `null` `externalIdField`, unregistered `SObjectType`, field-to-object mismatch, non-External-ID/non-IdLookup fields, non-`__e` SObjects in `registerPublish`, or failed `EventBus.publish` `Database.SaveResult`. Any exception in `commitWork()` rolls back to the `Savepoint` and re-throws.
- **`SOQLBuilder`**: `buildCountQuery()` throws `SOQLBuilderException` if `sObjectName` is blank.

---

## 5. Frontend Design (Lightning Web Components)

Not applicable — this enhancement targets the core Apex framework classes only.

---

## 6. Security & Access Control Design

### 6.1 Sharing & Record-Level Security

- **Class Sharing**: `SObjectUnitOfWork`, `SOQLBuilder`, and `SObjectSelector` remain `public inherited sharing`.
- **User Mode Propagation**:
    - `SObjectUnitOfWork.registerUpsert` executes `Database.upsert(upserts, extIdField, true, this.accessLevel)`, enforcing `AccessLevel.USER_MODE` when configured via constructor or `withUserMode()`.
    - `SOQLBuilder.executeCount()` passes `AccessLevel.USER_MODE` to `Database.countQuery` / `Database.countQueryWithBinds` when `withUserMode()` is enabled.
    - `SObjectSelector.selectMapById(Set<Id>)` delegates to `selectById(Set<Id>)`, preserving `withUserMode()`.

---

## 7. Testing & Quality Assurance Strategy

### 7.1 Apex Unit Tests

| Test Class              | Test Method                                            | Acceptance Criterion | Verified Behavior                                                                                                                                                |
| :---------------------- | :----------------------------------------------------- | :------------------- | :--------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `SObjectUnitOfWorkTest` | `testRegisterUpsert_positiveAndUserMode`               | AC-2                 | Upserts existing + new `Account` records via `Account.Id`, verifies null-safety, and verifies `USER_MODE` blocks unauthorized upsert.                            |
| `SObjectUnitOfWorkTest` | `testRegisterUpsert_negativeValidations`               | AC-2                 | Verifies `UnitOfWorkException` for null `externalIdField`, unregistered `SObjectType`, non-IdLookup field (`Account.Name`), and mismatched field (`Contact.Id`). |
| `SObjectUnitOfWorkTest` | `testRegisterPublish_validationAndNullSafety`          | AC-1                 | Verifies `registerPublish` null-safety and that non-`__e` SObjects throw `UnitOfWorkException`.                                                                  |
| `SObjectUnitOfWorkTest` | `testRegisterEmail_positiveAndRollbackSafety`          | AC-1                 | Verifies `Limits.getEmailInvocations() == 1` on `commitWork()` success and no email dispatch when DML fails and rolls back.                                      |
| `SObjectUnitOfWorkTest` | `testClear_clearsAllQueues`                            | AC-1, AC-2           | Verifies `clear()` empties `new`, `dirty`, `delete`, `upsert`, and `email` queues before `commitWork()`.                                                         |
| `SOQLBuilderTest`       | `testForUpdate`                                        | AC-3                 | Verifies `forUpdate()` appends `FOR UPDATE` at the end of `build()`.                                                                                             |
| `SOQLBuilderTest`       | `testExecuteCount`                                     | AC-3                 | Verifies `executeCount()` with `WHERE`, `.bind()`, `.withUserMode()`, `.withSecurityEnforced()`, and verifies `ORDER BY`/`LIMIT`/`FOR UPDATE` are omitted.       |
| `SObjectSelectorTest`   | `testSelectMapById_nullAndEmptyGuard`                  | AC-4                 | Verifies `selectMapById(null)` and `selectMapById(new Set<Id>())` return empty maps with 0 SOQL queries.                                                         |
| `SObjectSelectorTest`   | `testSelectMapById_returnsKeyedMapAndRespectsUserMode` | AC-4                 | Verifies `selectMapById(ids)` returns `Map<Id, SObject>` keyed by `Id` with `withUserMode()`.                                                                    |

---

## 8. Deployment & Operations Checklist

### 8.1 Metadata Components Inventory (`force-app/main/default/`)

- [x] `classes/SObjectUnitOfWork.cls`
- [x] `classes/SObjectUnitOfWorkTest.cls`
- [x] `classes/SOQLBuilder.cls`
- [x] `classes/SOQLBuilderTest.cls`
- [x] `classes/SObjectSelector.cls`
- [x] `classes/SObjectSelectorTest.cls`

### 8.2 Deployment Commands

```bash
# Deploy core framework classes and run unit tests
sf project deploy start \
    --source-dir force-app/main/default \
    --test-level RunSpecifiedTests \
    --tests SObjectUnitOfWorkTest SOQLBuilderTest SObjectSelectorTest
```
