# Technical Solution Blueprint: Core Class Enhancements (#6)

## 1. Architectural Overview

- **Functional Spec Reference**: [`docs/specs/core-class-enhancements.md`](../specs/core-class-enhancements.md)
- **Architect**: Salesforce Technical Architect Subagent (`sfdc-architect`)
- **Target API Version**: `67.0`
- **Recommended Pattern**: Programmatic Apex Framework Enhancements (`inherited sharing`, fluent Builder/UoW/Selector APIs, Savepoint-protected post-DML dispatch)

### 1.1 Declarative vs. Programmatic Justification

| Requirement Area                     | Chosen Approach (Declarative / Code)            | Architectural Rationale                                                                                                                                             |
| :----------------------------------- | :---------------------------------------------- | :------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Transaction & Post-DML Orchestration | Apex (`SObjectUnitOfWork`, `inherited sharing`) | Declarative Flows cannot provide a generic, cross-SObject programmatic Unit of Work with External ID upserts and Savepoint-guarded post-DML event/email dispatch.   |
| Dynamic Query Locking & Counting     | Apex (`SOQLBuilder`, `inherited sharing`)       | Dynamic `FOR UPDATE` locking and `Database.countQuery` / `Database.countQueryWithBinds` with `AccessLevel` propagation belong in the framework's query builder.     |
| Indexed Selector Lookup              | Apex (`SObjectSelector`, `inherited sharing`)   | `selectMapById(Set<Id>)` eliminates repetitive map-building boilerplate across callers while reusing `selectById()` validation, binds, and `USER_MODE` propagation. |

---

## 2. Proposed Metadata & Component Manifest (`force-app/main/default/`)

| Component Type  | API Name                | Target Path                         | Action (Create / Modify) | Technical Specification                                                                                                  |
| :-------------- | :---------------------- | :---------------------------------- | :----------------------- | :----------------------------------------------------------------------------------------------------------------------- |
| Apex Class      | `SObjectUnitOfWork`     | `classes/SObjectUnitOfWork.cls`     | Modify                   | Add `registerPublish`, `registerEmail`, `registerUpsert` (single & list overloads), update `clear()` and `commitWork()`. |
| Apex Class      | `SOQLBuilder`           | `classes/SOQLBuilder.cls`           | Modify                   | Add `forUpdate()`, `executeCount()`, and private `buildCountQuery()`.                                                    |
| Apex Class      | `SObjectSelector`       | `classes/SObjectSelector.cls`       | Modify                   | Add `selectMapById(Set<Id> ids)`.                                                                                        |
| Apex Test Class | `SObjectUnitOfWorkTest` | `classes/SObjectUnitOfWorkTest.cls` | Modify                   | Add tests for `registerUpsert`, `registerPublish` validation, `registerEmail` + rollback safety, and `clear()`.          |
| Apex Test Class | `SOQLBuilderTest`       | `classes/SOQLBuilderTest.cls`       | Modify                   | Add tests for `forUpdate()` and `executeCount()` (with binds, `USER_MODE`, and ignored `ORDER BY`/`LIMIT`/`FOR UPDATE`). |
| Apex Test Class | `SObjectSelectorTest`   | `classes/SObjectSelectorTest.cls`   | Modify                   | Add tests for `selectMapById()` (null/empty 0-SOQL guard, keyed map results, `USER_MODE`).                               |
| Documentation   | `README.md`             | `README.md`                         | Modify                   | Document new methods and usage examples for `SObjectUnitOfWork`, `SOQLBuilder`, and `SObjectSelector`.                   |

---

## 3. Detailed Technical Design

### 3.1 `SObjectUnitOfWork.cls`

- **Sharing & Compatibility**: Keep `public inherited sharing class SObjectUnitOfWork`. All existing constructors and methods remain 100% backward compatible.
- **New Private State**:
    - `private Map<Schema.SObjectType, Map<Schema.SObjectField, List<SObject>>> upsertRecordsMap;` — initialized per `sObjectType` in the constructor (`new Map<Schema.SObjectField, List<SObject>>()`).
    - `private List<SObject> publishList;` — initialized as `new List<SObject>()`.
    - `private List<Messaging.SingleEmailMessage> emailList;` — initialized as `new List<Messaging.SingleEmailMessage>()`.
- **New Public Methods**:
    1. `public void registerUpsert(SObject record, Schema.SObjectField externalIdField)` & `public void registerUpsert(List<SObject> records, Schema.SObjectField externalIdField)`:
        - Null-safe: if `record == null` or `records == null`, return early (matching `registerNew` / `registerDirty` / `registerDelete`).
        - Validate `externalIdField != null`; otherwise throw `UnitOfWorkException('External ID field cannot be null.')`.
        - Validate `sObjectType` is registered via `validateSObjectType(sObjectType)`.
        - Validate `externalIdField` via `Schema.DescribeFieldResult`:
            - Confirm the field belongs to `sObjectType` (`sObjectType.getDescribe().fields.getMap().get(dfr.getName().toLowerCase()) == externalIdField`).
            - Confirm `dfr.isExternalId() || dfr.isIdLookup()` (allows both custom External ID `__c` fields and standard `Id` / lookup-ID fields while rejecting non-key fields like `Account.Name`).
        - Append `record` to `this.upsertRecordsMap.get(sObjectType).get(externalIdField)` (initializing the inner list if absent).
    2. `public void registerPublish(SObject platformEvent)` & `public void registerPublish(List<SObject> platformEvents)`:
        - Null-safe: if `platformEvent == null` or `platformEvents == null`, return early.
        - Validate `platformEvent.getSObjectType().getDescribe().getName().endsWith('__e')`; otherwise throw `UnitOfWorkException`.
        - Do **not** require `*__e` types in the constructor `sObjectTypes` list (Platform Events are non-DML, post-commit operations).
        - Append to `this.publishList`.
    3. `public void registerEmail(Messaging.SingleEmailMessage email)` & `public void registerEmail(List<Messaging.SingleEmailMessage> emails)`:
        - Null-safe: if `email == null` or `emails == null`, return early.
        - Append to `this.emailList`.
- **`clear()` Update**:
    - Clear `this.upsertRecordsMap.get(sObjectType).clear()` inside the `sObjectTypes` loop.
    - Clear `this.publishList.clear()` and `this.emailList.clear()`.
- **`commitWork()` Execution Order** (inside `Savepoint sp = Database.setSavepoint(); try { ... }`):
    1. **Inserts, Upserts, Updates** (in `sObjectTypes` dependency order):
        - Resolve relationships (`this.relationshipsMap.get(sObjectType)`).
        - `Database.insert(inserts, this.accessLevel)` if `!inserts.isEmpty()`.
        - For each `Schema.SObjectField extIdField` in `this.upsertRecordsMap.get(sObjectType).keySet()`:
          `Database.upsert(upserts, extIdField, true, this.accessLevel)` if `!upserts.isEmpty()`.
        - `Database.update(updates, this.accessLevel)` if `!updates.isEmpty()`.
    2. **Deletes** (in reverse `sObjectTypes` order, child-to-parent):
        - `Database.delete(deletes, this.accessLevel)` if `!deletes.isEmpty()`.
    3. **Post-DML Event Publishing** (only reached if all DML succeeds):
        - If `!this.publishList.isEmpty()`, call `List<Database.SaveResult> results = EventBus.publish(this.publishList);` and throw `UnitOfWorkException` if any `SaveResult` has `!sr.isSuccess()`.
    4. **Post-DML Email Dispatch** (only reached if all DML succeeds):
        - If `!this.emailList.isEmpty()`, call `Messaging.sendEmail(this.emailList, false);` (single bulkified invocation; `allOrNothing = false` avoids rolling back committed DML on transient recipient/deliverability issues while still incrementing `Limits.getEmailInvocations()` by 1).
    - If any DML throws, `catch (Exception e)` calls `Database.rollback(sp); throw e;`, guaranteeing neither events nor emails are dispatched.

### 3.2 `SOQLBuilder.cls`

- **New Private State**:
    - `private Boolean isForUpdate;` initialized to `false` in `SOQLBuilder(String sObjectName)`.
- **New Public Methods**:
    1. `public SOQLBuilder forUpdate()`:
        - Sets `this.isForUpdate = true; return this;`.
        - In `build()`, appends `' FOR UPDATE'` at the very end (after `OFFSET`) when `this.isForUpdate` is `true`.
    2. `public Integer executeCount()`:
        - Calls private `buildCountQuery()`, which constructs:
          `'SELECT COUNT() FROM ' + this.sObjectName` + optional `' WHERE ' + String.join(this.whereConditions, ' AND ')` + optional `' WITH SECURITY_ENFORCED'` (when `this.isSecurityEnforced && !this.isUserMode`).
        - Intentionally omits `selectFields`, `ORDER BY`, `LIMIT`, `OFFSET`, and `FOR UPDATE` so count queries remain valid SOQL.
        - Executes:
            - If `!this.bindMap.isEmpty()`: `Database.countQueryWithBinds(query, this.bindMap, this.isUserMode ? AccessLevel.USER_MODE : AccessLevel.SYSTEM_MODE)`.
            - Else if `this.isUserMode`: `Database.countQuery(query, AccessLevel.USER_MODE)`.
            - Else: `Database.countQuery(query)`.

### 3.3 `SObjectSelector.cls`

- **New Public Method**:
    ```apex
    public Map<Id, SObject> selectMapById(Set<Id> ids) {
        if (ids == null || ids.isEmpty()) {
            return new Map<Id, SObject>();
        }
        return new Map<Id, SObject>(selectById(ids));
    }
    ```
    - Returns an empty map with 0 SOQL queries for `null` or empty `ids`.
    - Delegates to `selectById(ids)` to preserve `validateDefaultFields()`, bind variable safety, and `withUserMode()` propagation.

---

## 4. Security, Governor Limits & Scope Guardrails

- **Sharing & AccessLevel**: All three classes remain `inherited sharing`. `SObjectUnitOfWork.registerUpsert` respects `this.accessLevel` (`SYSTEM_MODE` default or `USER_MODE` via constructor/`withUserMode()`). `SOQLBuilder.executeCount()` and `SObjectSelector.selectMapById()` respect `withUserMode()`.
- **Bulkification**: `Database.upsert`, `EventBus.publish`, and `Messaging.sendEmail` each execute once per batch/type rather than per record.
- **Out of Scope**: Do **not** modify Item #9's deferred `SObjectUnitOfWork` edge cases (`registerDirty` field merge, self-referential `parentId` resolution).

---

## 5. Verification & Test Plan for `sfdc-dev`

1. **`SObjectUnitOfWorkTest.cls`**:
    - `registerUpsert` positive test (insert new + update existing via `Account.Id` or External ID, plus `USER_MODE` check with restricted user).
    - `registerUpsert` negative tests (null `externalIdField`, unregistered `SObjectType`, non-IdLookup field like `Account.Name`).
    - `registerPublish` validation test (non-`__e` SObject throws `UnitOfWorkException`; null-safety; note: only publish a real `*__e` if one exists in the org/metadata, otherwise test validation & `clear()`).
    - `registerEmail` positive (`Limits.getEmailInvocations() == 1` after `commitWork()`) and rollback negative (`Limits.getEmailInvocations() == 0` when DML fails).
    - `clear()` test verifying all queues (`new`, `dirty`, `delete`, `upsert`, `publish`, `email`) are cleared.
2. **`SOQLBuilderTest.cls`**:
    - `forUpdate()` appends `FOR UPDATE` at the end of `build()`.
    - `executeCount()` returns accurate `Integer` count with `WHERE`, `.bind()`, `.withUserMode()`, and ignores `ORDER BY` / `LIMIT` / `FOR UPDATE`.
3. **`SObjectSelectorTest.cls`**:
    - `selectMapById(null)` and `selectMapById(new Set<Id>())` return empty map with `0` SOQL queries.
    - `selectMapById(ids)` returns `Map<Id, SObject>` keyed by `Id` and respects `withUserMode()`.
4. **CLI & Formatting Checks**:
    - Run `sf apex run test` on `SObjectUnitOfWorkTest`, `SOQLBuilderTest`, `SObjectSelectorTest` (or full suite) and Prettier/lint checks.
    - Update `README.md` and author `docs/design/core-class-enhancements-detailed-design.md`.
