# Technical Solution Blueprint: Apex Framework Security, Reliability & Scalability Refactoring

## 1. Architectural Overview

- **Functional Spec Reference**: [`docs/specs/framework-refactoring.md`](../specs/framework-refactoring.md)
- **Architect**: Salesforce Technical Architect Subagent (`sfdc-architect`)
- **Target API Version**: `67.0` (verified in `sfdx-project.json`)
- **Recommended Pattern**: `inherited sharing` Core Framework + Opt-In `AccessLevel.USER_MODE` + Bind-Variable `SOQLBuilder` + Bulkified `SObjectSelector`

### 1.1 Scope Boundaries

- **Included**: Audit Items **#1, #2, #3, #4, #5, #6, #7, #10, and #11**.
- **Explicitly Excluded**:
    - **Item #8**: Do **not** extract business logic out of `AccountTriggerHandler` into a Service/Domain class; keep `AccountTriggerHandler` logic as-is (resolved by Item #1 in `TriggerHandler`).
    - **Item #9**: Do **not** refactor `SObjectUnitOfWork` edge cases (duplicate `registerDirty` merging or self-referential insert ordering).
- **Post-Implementation Cleanup Note**: Sample concrete selectors (`AccountSelector`, `LeadSelector`, `CaseSelector`, `ContactSelector`, and their `*Test` classes) as well as `AccountTrigger` and `AccountTriggerHandler` were subsequently removed from `force-app/main/default/` and moved to `README.md` as skeleton usage examples.

### 1.2 Declarative vs. Programmatic Justification

| Requirement Area                | Chosen Approach (Declarative / Code)    | Architectural Rationale                                                                                            |
| :------------------------------ | :-------------------------------------- | :----------------------------------------------------------------------------------------------------------------- |
| Trigger Context & Recursion     | Apex (`TriggerHandler`)                 | Core programmatic trigger dispatch framework; `AccountTriggerHandler` remains unchanged (Item #8 excluded).        |
| Dynamic Query & Bind Safety     | Apex (`SOQLBuilder`, `SObjectSelector`) | Centralized query builder with `Database.queryWithBinds`, `AccessLevel.USER_MODE`, and input validation.           |
| Transaction / DML Orchestration | Apex (`SObjectUnitOfWork`)              | Atomic savepoint-protected DML with configurable `System.AccessLevel` (`SYSTEM_MODE` default, `USER_MODE` opt-in). |
| Access Control                  | `inherited sharing` + `USER_MODE`       | Respects caller sharing context by default and enforces CRUD/FLS when `USER_MODE` is enabled.                      |

---

## 2. Proposed Metadata & Component Manifest (`force-app/main/default/`)

| Component Type    | API Name                                                                                                                                                                      | Target Path                     | Action             | Technical Specification                                                                                                                                                                                                                                      |
| :---------------- | :---------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | :------------------------------ | :----------------- | :----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Apex Class        | `TriggerHandler`                                                                                                                                                              | `classes/TriggerHandler.cls`    | Modify             | Item #1 (`TriggerHandler()` populates `newList`/`oldList`/`newMap`/`oldMap`), Item #2 (`public inherited sharing virtual class TriggerHandler`).                                                                                                             |
| Apex Class        | `SOQLBuilder`                                                                                                                                                                 | `classes/SOQLBuilder.cls`       | Modify             | Item #2 (`public inherited sharing class SOQLBuilder`), Item #4 (`SOQLBuilderException`, validate `sObjectName`, `limitCount >= 0`, `offsetCount >= 0`, non-empty `formatIds`), Item #6 (`escapeLike(String)`).                                              |
| Apex Class        | `SObjectSelector`                                                                                                                                                             | `classes/SObjectSelector.cls`   | Modify             | Item #2 (`inherited sharing`), Item #4 (`withUserMode()`, `DEFAULT_QUERY_LIMIT = 2000`), Item #7 (`selectAll(Integer limitCount)` and `selectAll()` delegating to default cap); remove redundant `ISObjectSelector` interface.                               |
| Apex Class        | `AccountSelector`                                                                                                                                                             | `classes/AccountSelector.cls`   | Modify             | Item #5 (null/blank guards + `:bind` variables), Item #6 (`selectByNameLike` wildcard escaping + blank guard), Item #7 (`selectByOwnerIds(Set<Id>)`).                                                                                                        |
| Apex Class        | `ContactSelector`                                                                                                                                                             | `classes/ContactSelector.cls`   | Modify             | Item #5 (null/blank guards + `:bind` variables for `selectByAccountId`, `selectByAccountIds`, `selectByEmail`, `selectByDepartment`).                                                                                                                        |
| Apex Class        | `CaseSelector`                                                                                                                                                                | `classes/CaseSelector.cls`      | Modify             | Item #5 (null/blank guards + `:bind` variables), Item #7 (`selectOpenCases(Integer limitCount)` + default cap, `selectByAccountIds(Set<Id>)`, `selectByContactIds(Set<Id>)`).                                                                                |
| Apex Class        | `LeadSelector`                                                                                                                                                                | `classes/LeadSelector.cls`      | Modify             | Item #5 (null/blank guards + `:bind` variables), Item #7 (`selectUnconvertedLeads(Integer limitCount)` + default cap).                                                                                                                                       |
| Apex Class        | `SObjectUnitOfWork`                                                                                                                                                           | `classes/SObjectUnitOfWork.cls` | Modify             | Item #2 (`public inherited sharing class`), Item #3 (`AccessLevel` constructor overload + `withUserMode()` + `Database.insert/update/delete(..., accessLevel)`), Item #11 (complete header `@description`); remove redundant `ISObjectUnitOfWork` interface. |
| Apex Test Classes | `TriggerHandlerTest`, `SOQLBuilderTest`, `SObjectSelectorTest`, `AccountSelectorTest`, `ContactSelectorTest`, `CaseSelectorTest`, `LeadSelectorTest`, `SObjectUnitOfWorkTest` | `classes/*Test.cls`             | Modify             | Item #10: Add bulk (200+), bind-variable, negative/null-input, wildcard, `System.runAs` sharing/FLS, and default-constructor trigger tests.                                                                                                                  |
| Documentation     | `README.md`                                                                                                                                                                   | `README.md`                     | Modify (if needed) | Item #11: Verify/clean any broken local file links or template placeholders.                                                                                                                                                                                 |

---

## 3. Detailed Component & Method Specifications

### 3.1 `TriggerHandler` (Items #1, #2)

- **Class declaration**: `public inherited sharing virtual class TriggerHandler`
- **Constructor fix (`TriggerHandler()`)**:
    - Currently calls `this.setTriggerContext();` without initializing `newList`, `oldList`, `newMap`, `oldMap` (unlike `TriggerHandler(String name)` at lines 103–110).
    - Extract a private helper `initTriggerContext()` called by both `TriggerHandler()` and `TriggerHandler(String name)`:
        ```apex
        private void initTriggerContext() {
            this.setTriggerContext();
            this.newList = Trigger.new;
            this.oldList = Trigger.old;
            this.newMap = Trigger.newMap;
            this.oldMap = Trigger.oldMap;
        }
        ```
- **Backward Compatibility**: `AccountTriggerHandler` (unchanged per Item #8 exclusion) and any subclass using `new MyHandler().run()` will now receive populated `newList`, `oldList`, `newMap`, `oldMap` during DML triggers, and `null` safely outside triggers.

### 3.2 `SOQLBuilder` (Items #2, #4, #6)

- **Class declaration**: `public inherited sharing class SOQLBuilder`
- **Exception**: Add `public class SOQLBuilderException extends Exception {}`
- **Validation**:
    - Constructor / `build()`: Throw `SOQLBuilderException` if `String.isBlank(this.sObjectName)`.
    - `setLimit(Integer limitCount)`: Throw `SOQLBuilderException` if `limitCount != null && limitCount < 0`.
    - `setOffset(Integer offsetCount)`: Throw `SOQLBuilderException` if `offsetCount != null && offsetCount < 0`.
    - `formatIds(Set<Id> ids)` / `formatIds(List<Id> ids)`: Filter out `null` elements; if the resulting set is empty, throw `SOQLBuilderException('Cannot format empty Id collection for SOQL IN clause.')` instead of returning `'()'` (prevents invalid `Id IN ()` SOQL).
- **Wildcard Escaping (Item #6)**:
    - Add `public static String escapeLike(String input)`:
        - Return `input` if `String.isBlank(input)`.
        - Escape `\`, `%`, and `_` in order:
          `input.replace('\\', '\\\\').replace('%', '\\%').replace('_', '\\_')`.
        - Note: When used with `.bind('term', pattern)` and `Database.queryWithBinds`, `String.escapeSingleQuotes` is **not** needed on the bound value (and would corrupt `O'Connor` into `O\'Connor` inside a bind variable!). Keep `SOQLBuilder.sanitize(String)` for legacy string-interpolated callers so existing tests (`SOQLBuilderTest.testSanitize`) remain 100% backward compatible.
- **Access-Level Consistency (Item #4)**:
    - In `execute()`:
        - If `!this.bindMap.isEmpty()`: `AccessLevel access = this.isUserMode ? AccessLevel.USER_MODE : AccessLevel.SYSTEM_MODE; return Database.queryWithBinds(query, this.bindMap, access);`
        - Else if `this.isUserMode`: `return Database.query(query, AccessLevel.USER_MODE);`
        - Else: `return Database.query(query);` (or `AccessLevel.SYSTEM_MODE` — keeping `Database.query(query)` preserves `inherited sharing` + `WITH SECURITY_ENFORCED` compatibility).

### 3.3 `SObjectSelector` (Items #2, #4, #7)

- **Class declaration**: `public inherited sharing abstract class SObjectSelector` (standalone abstract base class; `ISObjectSelector` removed)
- **Constants & State**:
    - `public static final Integer DEFAULT_QUERY_LIMIT = 2000;`
    - `private Boolean isUserMode = false;`
- **New/Updated Methods**:
    - `public SObjectSelector withUserMode()`: Sets `this.isUserMode = true; return this;` (and in `newQueryBuilder()`, if `this.isUserMode`, calls `builder.withUserMode()`).
    - `public List<SObject> selectAll()`: Delegates to `selectAll(DEFAULT_QUERY_LIMIT)`.
    - `public List<SObject> selectAll(Integer limitCount)`: Validates `limitCount == null || limitCount < 0` -> throws `SelectorException` (or treats `null` as `DEFAULT_QUERY_LIMIT` — throwing `SelectorException` on negative and defaulting `null` to `DEFAULT_QUERY_LIMIT` is safest); executes `newQueryBuilder().setLimit(effectiveLimit).execute()`. (Inherited automatically by `AccountSelector`, `ContactSelector`, `CaseSelector`, `LeadSelector`.)
    - `selectById(Set<Id> ids)`: Keep `if (ids == null || ids.isEmpty()) { return new List<SObject>(); }`, then migrate to bind variable:
        ```apex
        return newQueryBuilder()
            .whereCondition('Id IN :ids')
            .bind('ids', ids)
            .execute();
        ```

### 3.4 Concrete Selectors (Items #5, #6, #7)

All concrete selectors remain `public with sharing class ... extends SObjectSelector` and must:

1. Return an empty typed `List<...>` immediately when any filter parameter is `null` or `String.isBlank(...)` (or `Set<Id>` is `null`/`isEmpty()`).
2. Use `SOQLBuilder` `.bind(...)` instead of string concatenation.

- **`AccountSelector`**:
    - `selectByIndustry(String industry)` -> blank guard + `.whereCondition('Industry = :industry').bind('industry', industry)`
    - `selectByType(String accountType)` -> blank guard + `.whereCondition('Type = :accountType').bind('accountType', accountType)`
    - `selectByOwnerId(Id ownerId)` -> `null` guard + `.whereCondition('OwnerId = :ownerId').bind('ownerId', ownerId)`
    - **New (Item #7)**: `public List<Account> selectByOwnerIds(Set<Id> ownerIds)` -> null/empty guard + `.whereCondition('OwnerId IN :ownerIds').bind('ownerIds', ownerIds).orderBy('Name ASC').execute()`
    - `selectByNameLike(String searchTerm)` (Item #6) -> `if (String.isBlank(searchTerm)) return new List<Account>();` + `String pattern = '%' + SOQLBuilder.escapeLike(searchTerm.trim()) + '%';` + `.whereCondition('Name LIKE :pattern').bind('pattern', pattern).orderBy('Name ASC').execute()`
- **`ContactSelector`**:
    - `selectByAccountId(Id accountId)` -> `null` guard + `:accountId` bind
    - `selectByAccountIds(Set<Id> accountIds)` -> null/empty guard + `:accountIds` bind
    - `selectByEmail(String email)` -> blank guard + `:email` bind
    - `selectByDepartment(String department)` -> blank guard + `:department` bind
- **`CaseSelector`**:
    - `selectByAccountId(Id accountId)` -> `null` guard + `:accountId` bind
    - **New (Item #7)**: `public List<Case> selectByAccountIds(Set<Id> accountIds)` -> null/empty guard + `:accountIds` bind + `.orderBy('CreatedDate DESC')`
    - `selectByStatus(String status)` -> blank guard + `:status` bind
    - `selectByPriority(String priority)` -> blank guard + `:priority` bind
    - `selectOpenCases()` -> delegates to `selectOpenCases(DEFAULT_QUERY_LIMIT)`
    - **New (Item #7)**: `public List<Case> selectOpenCases(Integer limitCount)` -> `.whereCondition('IsClosed = false').orderBy('Priority ASC, CreatedDate DESC').setLimit(effectiveLimit).execute()`
    - `selectByContactId(Id contactId)` -> `null` guard + `:contactId` bind
    - **New (Item #7)**: `public List<Case> selectByContactIds(Set<Id> contactIds)` -> null/empty guard + `:contactIds` bind + `.orderBy('CreatedDate DESC')`
- **`LeadSelector`**:
    - `selectByStatus(String status)` -> blank guard + `:status` bind
    - `selectByLeadSource(String leadSource)` -> blank guard + `:leadSource` bind
    - `selectUnconvertedLeads()` -> delegates to `selectUnconvertedLeads(DEFAULT_QUERY_LIMIT)`
    - **New (Item #7)**: `public List<Lead> selectUnconvertedLeads(Integer limitCount)` -> `.whereCondition('IsConverted = false').orderBy('CreatedDate DESC').setLimit(effectiveLimit).execute()`
    - `selectByIndustry(String industry)` -> blank guard + `:industry` bind
    - `selectByEmail(String email)` -> blank guard + `:email` bind

### 3.5 `SObjectUnitOfWork` (Items #2, #3, #11)

- **Class declaration**: `public inherited sharing class SObjectUnitOfWork` (redundant `ISObjectUnitOfWork` interface removed)
- **AccessLevel Support (Item #3)**:
    - Add `private System.AccessLevel accessLevel;`
    - Existing 1-arg constructor `public SObjectUnitOfWork(List<Schema.SObjectType> sObjectTypes)` chains to `this(sObjectTypes, System.AccessLevel.SYSTEM_MODE);` (100% backward-compatible).
    - Add 2-arg constructor:
        ```apex
        public SObjectUnitOfWork(List<Schema.SObjectType> sObjectTypes, System.AccessLevel accessLevel)
        ```
        (throws `UnitOfWorkException('AccessLevel cannot be null.')` on explicit 2-arg `null` while 1-arg defaults to `SYSTEM_MODE`).
    - Add fluent `public SObjectUnitOfWork withUserMode()` setting `this.accessLevel = System.AccessLevel.USER_MODE; return this;`.
    - In `commitWork()`:
        - `Database.insert(inserts, this.accessLevel);`
        - `Database.update(updates, this.accessLevel);`
        - `Database.delete(deletes, this.accessLevel);`
- **Header Hygiene (Item #11)**:
    - Fill `@description` in `SObjectUnitOfWork.cls`.

---

## 4. Backward-Compatibility Notes

1. **Existing `SOQLBuilder.sanitize(String)` callers & `SOQLBuilderTest.testSanitize`**: Keep `SOQLBuilder.sanitize(String)` intact so existing tests and external callers continue to pass.
2. **Existing `SObjectUnitOfWork(List<SObjectType>)` callers**: Default `AccessLevel.SYSTEM_MODE` preserves existing behavior; `withUserMode()` and the 2-arg constructor are strictly opt-in.
3. **Existing `selectAll()`, `selectOpenCases()`, `selectUnconvertedLeads()` callers**: Default `DEFAULT_QUERY_LIMIT = 2000` is transparent for all normal/test data volumes while protecting against 50,000-row governor-limit failures.
4. **`AccountTriggerHandler` (Item #8 excluded)**: Kept untouched; `AccountTriggerHandler` tests will pass cleanly once `TriggerHandler()` initializes `newList`/`oldList`/`newMap`/`oldMap`.

---

## 5. Verification Requirements for `sfdc-dev`

1. Follow `.agents/skills/sfdc-dev-workflow/SKILL.md`.
2. **Apex Test Coverage**:
    - Run full local test suite (`sf apex run test` covering `TriggerHandlerTest`, `SOQLBuilderTest`, `SObjectSelectorTest`, `AccountSelectorTest`, `ContactSelectorTest`, `CaseSelectorTest`, `LeadSelectorTest`, `SObjectUnitOfWorkTest`, and any `AccountTriggerHandlerTest` if present).
    - Verify **100% pass rate** including:
        - `TriggerHandler` default constructor via real DML (`Account` insert + update).
        - Null/blank/empty-set negative tests on all selectors (asserting 0 SOQL queries via `Limits.getQueries()`).
        - `SOQLBuilder` bind-variable execution, `escapeLike` with `%` and `_`, and `SOQLBuilderException` on invalid inputs.
        - Bulk tests (**200+ records**) for `SObjectUnitOfWork` and bulk selector ID overloads.
        - `System.runAs` tests with a restricted/standard profile user verifying `USER_MODE` enforcement in `SObjectSelector`/`SOQLBuilder` and `SObjectUnitOfWork`.
3. **Code Quality / Linting**:
    - Run Prettier / ESLint / Apex static analysis (`sf code-analyzer run` or repo scripts if configured) with 0 errors.
4. **Detailed Design Doc**:
    - Author `docs/design/framework-refactoring-detailed-design.md` after implementation.
