# Functional Specification: Apex Framework Security, Reliability & Scalability Refactoring

## 1. User Story

- **As a** Salesforce Administrator and CRM Development Team
- **I want to** remediate the runtime reliability, data security, governor-limit scalability, and test-quality gaps in the core Apex framework
- **So that** all trigger executions, data queries, and record persistence operations behave safely under real CRM workloads, respect user sharing and field permissions, and remain maintainable for future business features.

## 2. Scope & Business Rules

### In Scope

1. **Trigger Context Reliability (Item #1)**:
    - Any record save (`insert`, `update`, `delete`, `undelete`) handled by the framework must automatically receive valid trigger record lists and maps without requiring custom constructors.
2. **Sharing & Permission Enforcement (Items #2, #3, #4)**:
    - Core framework components must respect the caller's record-sharing rules by default (`inherited sharing`).
    - Query and persistence operations must support enforcing the running user's object and field-level permissions (`USER_MODE`).
3. **Query Safety, Bulkification & Governor-Limit Protection (Items #4, #5, #6, #7)**:
    - Lookup and filter queries must safely handle `null` or empty inputs by returning empty results rather than executing invalid or unintended queries.
    - Text search queries must treat special wildcard characters literally and avoid unbounded full-table scans where possible.
    - Unbounded list queries (`selectAll`, open cases, unconverted leads) must enforce or support explicit row limits to prevent governor-limit failures on large orgs.
    - Common single-record lookup queries must support bulk ID sets to avoid N+1 query patterns in batch/trigger flows.
    - Dynamic query construction must validate object names, empty ID collections, row limits/offsets, and apply consistent access-level rules.
4. **Automated Test Quality & Documentation Hygiene (Items #10, #11)**:
    - Automated tests must cover bound queries, bulk volumes (200+ records), user-mode/sharing behavior, and negative/empty inputs using consistent assertions.
    - Documentation and class header comments must remove template placeholders and broken local file links.

### Out of Scope (Explicitly Excluded)

- **Item #8**: Extracting business logic out of `AccountTriggerHandler` into a separate Service/Domain class is **excluded**. Trigger context initialization will be fixed in the base `TriggerHandler` instead.
- **Item #9**: `SObjectUnitOfWork` edge cases (`ISObjectUnitOfWork` interface parity for `clear()`, duplicate `registerDirty` merging, and self-referential insert ordering) are **deferred** for future research.

### Additional Requirements

- **Remove `ISObjectSelector`**: Remove `ISObjectSelector.cls` and `ISObjectSelector.cls-meta.xml`, remove `implements ISObjectSelector` from `SObjectSelector.cls`, and clean up any references in code, tests, and documentation.
- **Remove `ISObjectUnitOfWork`**: Remove `ISObjectUnitOfWork.cls` and `ISObjectUnitOfWork.cls-meta.xml`, remove `implements ISObjectUnitOfWork` from `SObjectUnitOfWork.cls`, and clean up any references in code, manifest, and documentation.
- **Remove Sample Concrete Selectors & Trigger**: Remove sample implementations (`AccountSelector`, `LeadSelector`, `CaseSelector`, `ContactSelector`, their `*Test` classes, `AccountTrigger`, and `AccountTriggerHandler`) from `force-app/main/default/` and document `AccountSelector`, `AccountTrigger`, and `AccountTriggerHandler` as skeleton usage examples in `README.md`.

## 3. Acceptance Criteria (Given / When / Then)

1. **AC-1 (Trigger Context Initialization)**:
    - **Given** a trigger invokes a handler using the default constructor (e.g., `new AccountTriggerHandler().run()`)
    - **When** records are inserted or updated via DML
    - **Then** the handler receives populated `newList`, `oldList`, `newMap`, and `oldMap` without throwing a `NullPointerException`.
2. **AC-2 (Sharing & User-Mode Enforcement)**:
    - **Given** a standard user without access to restricted records or fields
    - **When** data is queried via selectors or committed via `SObjectUnitOfWork` in user mode
    - **Then** sharing rules and object/field permissions are respected and unauthorized access is blocked.
3. **AC-3 (Null/Empty Input & Wildcard Safety)**:
    - **Given** a caller passes `null`, blank strings, or empty ID sets to selector or query-builder methods
    - **When** the query is executed or built
    - **Then** no invalid SOQL (`Id IN ()` or `'null'`) is executed and an empty result (or clear validation exception for invalid builder parameters) is returned.
4. **AC-4 (Governor-Limit Protection & Bulkification)**:
    - **Given** an org with large data volumes or bulk transactions (200+ records)
    - **When** callers query records using selectors (including `selectAll`, open cases, unconverted leads, or bulk ID overloads)
    - **Then** row limits are respected and bulk ID sets execute in a single SOQL query.
5. **AC-5 (Test Suite & Documentation)**:
    - **Given** the refactored codebase
    - **When** the full Apex test suite and local quality checks run
    - **Then** all tests pass (including bulk, negative, bind, and `System.runAs` tests), and documentation/header placeholders are cleaned up.

## 4. Open Technical Questions for `sfdc-architect`

- Produce a Technical Solution Blueprint at `docs/architecture/framework-refactoring-blueprint.md` covering exact class/method signatures, backward-compatibility considerations for existing callers/tests, and verification criteria for `sfdc-dev` (strictly excluding Item #8 refactoring and Item #9).
