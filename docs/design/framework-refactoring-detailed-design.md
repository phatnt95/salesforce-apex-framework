# Detailed Design Document: Apex Framework Security, Reliability & Scalability Refactoring

## 1. Document Overview & Metadata

| Attribute                         | Details                                                                                                      |
| :-------------------------------- | :----------------------------------------------------------------------------------------------------------- |
| **Feature Name**                  | `Apex Framework Security, Reliability & Scalability Refactoring`                                             |
| **Functional Spec Reference**     | [`docs/specs/framework-refactoring.md`](../specs/framework-refactoring.md)                                   |
| **Architect Blueprint Reference** | [`docs/architecture/framework-refactoring-blueprint.md`](../architecture/framework-refactoring-blueprint.md) |
| **Author**                        | Salesforce Developer Subagent (`sfdc-dev`)                                                                   |
| **Salesforce API Version**        | `67.0`                                                                                                       |
| **Status**                        | `Implemented`                                                                                                |

### 1.1 Executive Summary

This refactoring remediates runtime reliability, data security, governor-limit scalability, and automated test-quality gaps across the core Apex framework (`TriggerHandler`, `SOQLBuilder`, `SObjectSelector`, concrete selectors, and `SObjectUnitOfWork`) while strictly preserving backward compatibility for existing callers.

Key architectural improvements:

- **Trigger Context Initialization (Item #1)**: `TriggerHandler()` now delegates to `initTriggerContext()`, populating `newList`, `oldList`, `newMap`, and `oldMap` for default-constructor handlers such as `AccountTriggerHandler`.
- **Caller-Aware Sharing & Opt-In User Mode (Items #2, #3, #4)**: Core framework base classes (`TriggerHandler`, `SOQLBuilder`, `SObjectSelector`, `SObjectUnitOfWork`) use `inherited sharing`. `SObjectSelector` and `SObjectUnitOfWork` provide opt-in `withUserMode()` (and `AccessLevel` constructor overload on `SObjectUnitOfWork`), defaulting to `SYSTEM_MODE` for backward compatibility.
- **Query Safety, Bind Variables & Wildcard Escaping (Items #4, #5, #6)**: Concrete selectors guard `null`/blank/empty inputs with zero-SOQL early returns, use `Database.queryWithBinds` via `.bind(...)`, and escape `LIKE` wildcards (`\`, `%`, `_`) via `SOQLBuilder.escapeLike(String)`. `SOQLBuilder` validates `sObjectName`, `SObjectType`, non-negative `LIMIT`/`OFFSET`, and non-empty `formatIds(...)` inputs, throwing `SOQLBuilderException`.
- **Governor-Limit Protection & Bulkification (Item #7)**: `SObjectSelector.selectAll()`, `CaseSelector.selectOpenCases()`, and `LeadSelector.selectUnconvertedLeads()` enforce `DEFAULT_QUERY_LIMIT = 2000` with explicit `(Integer limitCount)` overloads. Bulk `Set<Id>` overloads (`AccountSelector.selectByOwnerIds`, `CaseSelector.selectByAccountIds`, `CaseSelector.selectByContactIds`) eliminate N+1 query patterns.
- **Explicit Exclusions**: Item #8 (`AccountTriggerHandler` business logic extraction) and Item #9 (`SObjectUnitOfWork` duplicate `registerDirty` merging and self-referential insert ordering) were intentionally left untouched. Redundant interfaces (`ISObjectSelector` and `ISObjectUnitOfWork`) were removed.
- **Sample Component Cleanup**: Sample concrete selectors (`AccountSelector`, `LeadSelector`, `CaseSelector`, `ContactSelector`, and their `*Test` classes) as well as `AccountTrigger` and `AccountTriggerHandler` were removed from `force-app/main/default/` and `manifest/package.xml`, with `AccountSelector`, `AccountTrigger`, and `AccountTriggerHandler` retained in `README.md` as skeleton usage examples (method signatures and comments only).

---

## 2. Solution Architecture & Data Flow

### 2.1 Component Architecture Diagram

```mermaid
sequenceDiagram
    actor Caller as Trigger / Service / Controller
    participant TH as TriggerHandler (inherited sharing)
    participant SEL as Concrete Selector (with sharing)
    participant BASE as SObjectSelector (inherited sharing)
    participant QB as SOQLBuilder (inherited sharing)
    participant UOW as SObjectUnitOfWork (inherited sharing)
    participant DB as Salesforce Database

    Caller->>TH: new AccountTriggerHandler().run()
    TH->>TH: initTriggerContext() populates newList/oldList/newMap/oldMap
    TH->>SEL: selectByAccountIds(ids) / withUserMode()
    SEL->>SEL: Null/Blank/Empty guard (0 SOQL if empty)
    SEL->>BASE: newQueryBuilder()
    BASE->>QB: Propagates isUserMode & default fields
    QB->>DB: Database.queryWithBinds(query, bindMap, AccessLevel)
    DB-->>SEL: List<SObject>
    SEL-->>TH: Typed List<SObject>
    TH->>UOW: registerNew / registerDirty / registerDelete
    TH->>UOW: commitWork()
    UOW->>DB: Database.insert/update/delete(..., accessLevel)
```

---

## 3. Data Model & Schema Design

### 3.1 Standard & Custom Objects

No custom objects or custom fields were added or modified. The framework operates against standard Salesforce CRM objects:

| Object API Name | Type     | Sharing Model (OWD)                                | Purpose in Solution                                                                                  |
| :-------------- | :------- | :------------------------------------------------- | :--------------------------------------------------------------------------------------------------- |
| `Account`       | Standard | Org Default (`inherited sharing` / `with sharing`) | Trigger handler target (`AccountTriggerHandler`) and `AccountSelector` / `SObjectUnitOfWork` target. |
| `Contact`       | Standard | Org Default                                        | `ContactSelector` and parent-child relationship target in `SObjectUnitOfWork`.                       |
| `Case`          | Standard | Org Default                                        | `CaseSelector` target (open cases, Account/Contact bulk lookups).                                    |
| `Lead`          | Standard | Org Default                                        | `LeadSelector` target (unconverted leads, status/source/industry/email lookups).                     |

### 3.2 Fields Specification

N/A — No schema changes introduced.

---

## 4. Backend Design (Apex & Automation)

### 4.1 Apex Classes & Methods

| Class / Interface   | Sharing Declaration                       | Key New / Modified Signatures                                                                                                                                 | Description                                                                                                                                                                                                             |
| :------------------ | :---------------------------------------- | :------------------------------------------------------------------------------------------------------------------------------------------------------------ | :---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `TriggerHandler`    | `public inherited sharing virtual class`  | `public TriggerHandler()`, `private void initTriggerContext()`                                                                                                | Initializes `newList`, `oldList`, `newMap`, `oldMap` in both default and named constructors.                                                                                                                            |
| `SOQLBuilder`       | `public inherited sharing class`          | `SOQLBuilderException`, `public static String escapeLike(String input)`, `setLimit(Integer)`, `setOffset(Integer)`, `formatIds(Set<Id>/List<Id>)`             | Validates builder inputs, escapes LIKE wildcards, and throws `SOQLBuilderException` on blank SObject, negative limit/offset, or empty ID collections.                                                                   |
| `SObjectSelector`   | `public inherited sharing abstract class` | `public static final Integer DEFAULT_QUERY_LIMIT = 2000`, `public SObjectSelector withUserMode()`, `selectAll()`, `selectAll(Integer)`, `selectById(Set<Id>)` | Standalone abstract base class (redundant `ISObjectSelector` interface removed); propagates `isUserMode` to `newQueryBuilder()`, caps `selectAll()` at `2000`, and uses `:ids` bind variable in `selectById`.           |
| `AccountSelector`   | `public with sharing class`               | `selectByIndustry(String)`, `selectByType(String)`, `selectByOwnerId(Id)`, `selectByOwnerIds(Set<Id>)`, `selectByNameLike(String)`                            | Adds null/blank guards, bind variables, `escapeLike` for `Name LIKE`, and bulk `selectByOwnerIds`.                                                                                                                      |
| `ContactSelector`   | `public with sharing class`               | `selectByAccountId(Id)`, `selectByAccountIds(Set<Id>)`, `selectByEmail(String)`, `selectByDepartment(String)`                                                 | Adds null/blank guards and bind variables (`:accountId`, `:accountIds`, `:email`, `:department`).                                                                                                                       |
| `CaseSelector`      | `public with sharing class`               | `selectByAccountIds(Set<Id>)`, `selectByContactIds(Set<Id>)`, `selectOpenCases()`, `selectOpenCases(Integer limitCount)`                                      | Adds null/blank guards, bind variables, bulk ID overloads, and `DEFAULT_QUERY_LIMIT` cap on open cases.                                                                                                                 |
| `LeadSelector`      | `public with sharing class`               | `selectUnconvertedLeads()`, `selectUnconvertedLeads(Integer limitCount)`, `selectByStatus/LeadSource/Industry/Email`                                          | Adds null/blank guards, bind variables, and `DEFAULT_QUERY_LIMIT` cap on unconverted leads.                                                                                                                             |
| `SObjectUnitOfWork` | `public inherited sharing class`          | `public SObjectUnitOfWork(List<Schema.SObjectType>, System.AccessLevel)`, `public SObjectUnitOfWork withUserMode()`                                           | Standalone class (redundant `ISObjectUnitOfWork` interface removed); enforces configurable `System.AccessLevel` (`SYSTEM_MODE` default, `USER_MODE` opt-in) via `Database.insert/update/delete(..., this.accessLevel)`. |

### 4.2 SOQL Queries, Selective Filtering & Indexing

- **Query Structure**: All selector queries are built via `SObjectSelector.newQueryBuilder()` and executed via `SOQLBuilder.execute()`, using `Database.queryWithBinds(query, this.bindMap, access)` whenever bind variables are present.
- **Selectivity & Performance**:
    - `Id IN :ids`, `OwnerId IN :ownerIds`, `AccountId IN :accountIds`, `ContactId IN :contactIds`, and `Email = :email` leverage standard Salesforce indexes.
    - `selectAll()`, `selectOpenCases()`, and `selectUnconvertedLeads()` enforce `DEFAULT_QUERY_LIMIT = 2000` by default to prevent 50,000-row governor-limit failures.
    - `selectByNameLike(String searchTerm)` trims and escapes `\`, `%`, and `_` via `SOQLBuilder.escapeLike(...)` before wrapping in `%...%` and binding `:pattern`.

### 4.3 Governor Limits & Bulkification Analysis

| Resource / Limit    | Governor Limit (Synchronous) | Solution Usage                                         | Mitigation Strategy                                                                                                                         |
| :------------------ | :--------------------------- | :----------------------------------------------------- | :------------------------------------------------------------------------------------------------------------------------------------------ |
| **SOQL Queries**    | 100                          | 0 on empty/null inputs; 1 per bulk selector call       | Early return on `null`/blank/`isEmpty()` inputs; bulk `Set<Id>` overloads (`selectByOwnerIds`, `selectByAccountIds`, `selectByContactIds`). |
| **SOQL Query Rows** | 50,000                       | Max 2,000 by default on unbounded list queries         | `DEFAULT_QUERY_LIMIT = 2000` in `SObjectSelector.selectAll()`, `CaseSelector.selectOpenCases()`, `LeadSelector.selectUnconvertedLeads()`.   |
| **DML Statements**  | 150                          | 1 per SObjectType per operation (insert/update/delete) | `SObjectUnitOfWork` batches all records per `SObjectType` into list-based `Database.*(..., accessLevel)` calls inside a `Savepoint`.        |

### 4.4 Error & Exception Handling

- `SOQLBuilder.SOQLBuilderException`: Thrown on blank `sObjectName`, null `SObjectType`, negative `setLimit`/`setOffset`, or empty/null-only `formatIds(...)`.
- `SObjectSelector.SelectorException`: Thrown on missing `Id` or empty `getDefaultFields()`, and on negative `limitCount` in `selectAll(Integer)`, `selectOpenCases(Integer)`, and `selectUnconvertedLeads(Integer)`.
- `SObjectUnitOfWork.UnitOfWorkException`: Thrown on null/empty `sObjectTypes`, explicit `null` `AccessLevel` in 2-arg constructor, unregistered `SObjectType`, missing `Id` on dirty/delete, or unresolved parent `Id`.
- `commitWork()` wraps DML in `Database.setSavepoint()` and calls `Database.rollback(sp)` before re-throwing any `DmlException` / `SecurityException`.

---

## 5. Frontend Design (Lightning Web Components)

N/A — This refactoring is scoped exclusively to the Apex framework (`force-app/main/default/classes/`) and repository documentation (`README.md`).

---

## 6. Security & Access Control Design

### 6.1 Sharing & Record-Level Security

- **Class Sharing**: Core framework classes (`TriggerHandler`, `SOQLBuilder`, `SObjectSelector`, `SObjectUnitOfWork`) declare `inherited sharing`, respecting the calling context's sharing rules by default. Concrete selectors (`AccountSelector`, `ContactSelector`, `CaseSelector`, `LeadSelector`) declare `with sharing`.
- **Field & Object Security**:
    - `SObjectSelector.withUserMode()` propagates `withUserMode()` to `SOQLBuilder`, executing queries with `AccessLevel.USER_MODE`.
    - `SObjectUnitOfWork` supports `new SObjectUnitOfWork(types, System.AccessLevel.USER_MODE)` and `.withUserMode()`, executing `Database.insert/update/delete(..., this.accessLevel)`.
    - `SYSTEM_MODE` remains the default when `withUserMode()` is not invoked, preserving backward compatibility.

### 6.2 Permission Sets

N/A — No custom Permission Sets were added. Access control is enforced dynamically against the running user's profile and permission sets when `USER_MODE` is enabled.

---

## 7. Testing & Quality Assurance Strategy

### 7.1 Apex Unit Tests Mapping to Acceptance Criteria

| Test Class              | Test Method(s)                                                                                                                                             | Acceptance Criterion   | Verified Behavior                                                                                                                            |
| :---------------------- | :--------------------------------------------------------------------------------------------------------------------------------------------------------- | :--------------------- | :------------------------------------------------------------------------------------------------------------------------------------------- |
| `TriggerHandlerTest`    | `testAccountTriggerBypassInRealDml`, `testAccountTriggerDeleteAndUndelete`, `testAccountTriggerDefaultConstructorBulkDml`                                  | AC-1, AC-5             | Default constructor populates `newList`/`oldMap` for single and bulk (205-record) insert/update DML without NPE.                             |
| `SOQLBuilderTest`       | `testBindExecution`, `testEscapeLike`, `testValidationExceptions`, `testSanitize`                                                                          | AC-2, AC-3, AC-5       | Bind variable execution (`USER_MODE` & `SYSTEM_MODE`), LIKE wildcard escaping (`%`, `_`, `\`), and `SOQLBuilderException` on invalid inputs. |
| `SObjectSelectorTest`   | `testSelectAll_withLimitAndNegativeValidation`, `testSelectById_bulk200Plus`, `testWithUserMode_runAsRestrictedUser`, `testSelectById_nullSetReturnsEmpty` | AC-2, AC-3, AC-4, AC-5 | Row limit enforcement, 205-record single-query `selectById`, `System.runAs` `USER_MODE` enforcement, and 0 SOQL on null input.               |
| `AccountSelectorTest`   | `testSelectByOwnerIdAndOwnerIds`, `testSelectByNameLike_wildcardEscaping`, `testNullAndBlankGuards_zeroQueries`                                            | AC-3, AC-4, AC-5       | Bulk `selectByOwnerIds`, literal `%` / `_` matching, and 0 SOQL queries on null/blank inputs.                                                |
| `ContactSelectorTest`   | `testSelectByAccountIds_bulk200Plus`, `testNullAndBlankGuards_zeroQueries`                                                                                 | AC-3, AC-4, AC-5       | 205-record `selectByAccountIds` in 1 SOQL query; 0 SOQL on null/blank inputs.                                                                |
| `CaseSelectorTest`      | `testSelectByAccountIdsAndContactIds`, `testSelectOpenCases_withLimitAndNegativeValidation`, `testNullAndBlankGuards_zeroQueries`                          | AC-3, AC-4, AC-5       | Bulk Account/Contact ID lookups, `selectOpenCases(Integer)` cap/validation, and 0 SOQL on null/blank inputs.                                 |
| `LeadSelectorTest`      | `testSelectUnconvertedLeads_withLimitAndNegativeValidation`, `testNullAndBlankGuards_zeroQueries`                                                          | AC-3, AC-4, AC-5       | `selectUnconvertedLeads(Integer)` cap/validation and 0 SOQL on null/blank inputs.                                                            |
| `SObjectUnitOfWorkTest` | `testBulk200PlusRecords`, `testAccessLevelAndWithUserMode`                                                                                                 | AC-2, AC-4, AC-5       | 205-Account + 205-Contact relational insert, null `AccessLevel` guard, and `System.runAs` `USER_MODE` DML enforcement.                       |

### 7.2 LWC Jest Unit Tests

N/A — No LWC components were added or modified.

---

## 8. Deployment & Operations Checklist

### 8.1 Metadata Components Inventory (`force-app/main/default/`)

- [x] `classes/TriggerHandler.cls`
- [x] `classes/TriggerHandlerTest.cls`
- [x] `classes/SOQLBuilder.cls`
- [x] `classes/SOQLBuilderTest.cls`
- [x] `classes/SObjectSelector.cls`
- [x] `classes/SObjectSelectorTest.cls`
- [x] `classes/AccountSelector.cls`
- [x] `classes/AccountSelectorTest.cls`
- [x] `classes/ContactSelector.cls`
- [x] `classes/ContactSelectorTest.cls`
- [x] `classes/CaseSelector.cls`
- [x] `classes/CaseSelectorTest.cls`
- [x] `classes/LeadSelector.cls`
- [x] `classes/LeadSelectorTest.cls`
- [x] `classes/SObjectUnitOfWork.cls`
- [x] `classes/SObjectUnitOfWorkTest.cls`
- [x] `README.md` (broken local links fixed)

### 8.2 Deployment Commands

```bash
# Deploy refactored framework and run all framework unit tests
sf project deploy start \
    --source-dir force-app/main/default \
    --target-org <target-org-alias> \
    --test-level RunSpecifiedTests \
    --tests TriggerHandlerTest \
    --tests SOQLBuilderTest \
    --tests SObjectSelectorTest \
    --tests AccountSelectorTest \
    --tests ContactSelectorTest \
    --tests CaseSelectorTest \
    --tests LeadSelectorTest \
    --tests SObjectUnitOfWorkTest \
    --wait 10
```

### 8.3 Post-Deployment Configuration Steps

1. Verify all 8 Apex test classes achieve 100% pass rate in the target org.
2. No manual Permission Set assignments or Custom Metadata changes are required; callers wishing to enforce FLS/CRUD opt in via `.withUserMode()` on selectors or `SObjectUnitOfWork`.
