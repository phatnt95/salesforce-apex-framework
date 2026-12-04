# Functional Specification: Core Class Enhancements (#6)

## 1. User Stories

- **As a** CRM Integration & Automation Developer
    - **I want** `SObjectUnitOfWork` to support upserts by External ID, post-DML Platform Event publishing, and post-DML email sending
    - **So that** downstream notifications and integration events only fire when database changes succeed, and external syncs remain atomic.
- **As a** Salesforce Business Logic Developer
    - **I want** `SOQLBuilder` and `SObjectSelector` to support row locking (`FOR UPDATE`), record counting (`COUNT()`), and direct `Map<Id, SObject>` retrieval
    - **So that** concurrent updates stay consistent, count checks avoid unnecessary data transfer, and callers avoid repetitive map-building loops.

## 2. Business Rules & Functional Behavior

- **Post-Commit Event & Email Dispatch (`registerPublish`, `registerEmail`)**:
    - Events and emails registered on the Unit of Work must be held until all database DML operations (`insert`, `upsert`, `update`, `delete`) succeed.
    - If any DML operation fails and rolls back, registered events must **not** be published and registered emails must **not** be sent.
- **External ID Upsert (`registerUpsert`)**:
    - Callers can register records with a designated External ID field to be upserted in dependency order alongside inserts, updates, and deletes, respecting the Unit of Work's configured `AccessLevel`.
- **Row Locking (`forUpdate`)**:
    - Query builders can opt into record locking (`FOR UPDATE`) for critical read-then-update transactions.
- **Record Counting (`executeCount`)**:
    - Query builders can return an integer count of matching records (`SELECT COUNT()`) respecting the same `WHERE` conditions and sharing/access level.
- **Indexed Map Retrieval (`selectMapById`)**:
    - Selectors can return `Map<Id, SObject>` directly for a `Set<Id>`, returning an empty map when given `null` or empty input.

## 3. Acceptance Criteria (Given / When / Then)

1. **AC-1 (Post-DML Event Publishing & Email Sending)**:
    - **Given** a Unit of Work has registered DML records alongside Platform Events (`registerPublish`) and/or emails (`registerEmail`)
    - **When** `commitWork()` succeeds
    - **Then** DML commits first, followed by publishing the events and sending the emails; if DML fails and rolls back, neither events nor emails are dispatched.
2. **AC-2 (External ID Upsert)**:
    - **Given** a Unit of Work registers records via `registerUpsert(record, externalIdField)`
    - **When** `commitWork()` executes
    - **Then** records are upserted using the specified External ID field within the savepoint-protected transaction and respect `USER_MODE` when enabled.
3. **AC-3 (`SOQLBuilder.forUpdate()` & `executeCount()`)**:
    - **Given** a `SOQLBuilder` query configured with `.forUpdate()` or `.executeCount()`
    - **When** built or executed
    - **Then** `.forUpdate()` appends `FOR UPDATE` to the SOQL string, and `.executeCount()` returns the accurate `Integer` count matching the `WHERE` filters (and bind variables / access level).
4. **AC-4 (`SObjectSelector.selectMapById`)**:
    - **Given** a `Set<Id>` passed to `selectMapById(ids)`
    - **When** executed
    - **Then** it returns a `Map<Id, SObject>` keyed by record ID (or an empty map with 0 SOQL queries if `ids` is `null` or empty).
5. **AC-5 (Automated Tests & Documentation)**:
    - **Given** the enhanced `SObjectUnitOfWork`, `SOQLBuilder`, and `SObjectSelector`
    - **When** unit tests and formatting checks run
    - **Then** tests cover all new methods (including negative/rollback cases), `README.md` is updated, and formatting passes.

## 4. Open Technical Questions for `sfdc-architect`

- Author the Technical Solution Blueprint at `docs/architecture/core-class-enhancements-blueprint.md` specifying exact signatures, DML/publish/email ordering in `SObjectUnitOfWork.commitWork()`, `Database.upsert` with `Schema.SObjectField` + `AccessLevel`, `SOQLBuilder.executeCount()` with `Database.countQuery` / `Database.countQueryWithBinds`, and test plan.
