# Salesforce Apex Framework

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](https://opensource.org/licenses/MIT)
[![API Version](https://img.shields.io/badge/API%20Version-67.0-brightgreen.svg)](https://developer.salesforce.com/)
[![Apex Tests](https://img.shields.io/badge/Tests-100%25%20Passing-success.svg)](#testing)

A lightweight, enterprise-ready Apex framework for building scalable and maintainable Salesforce applications. It establishes a consistent architecture for data retrieval, dynamic SOQL construction, transaction management, and automated test data generation.

---

## Table of Contents

- [Overview](#overview)
- [Quick Deploy](#quick-deploy)
- [Architecture](#architecture)
- [Core Components](#core-components)
    - [TriggerHandler](#triggerhandler)
    - [BypassManager](#bypassmanager)
    - [FeatureFlag](#featureflag)
    - [SOQLBuilder](#soqlbuilder)
    - [SObjectSelector](#sobjectselector)
    - [SObjectUnitOfWork](#sobjectunitofwork)
    - [TestDataFactory](#testdatafactory)
- [Project Structure](#project-structure)
- [Design Principles](#design-principles)
- [Testing](#testing)
- [Salesforce CLI Commands](#salesforce-cli-commands)
- [AI Coding Agent Integration](#ai-coding-agent-integration)
- [License](#license)

---

## Overview

The framework provides foundational building blocks designed to enforce separation of concerns in enterprise Apex codebases:

- **`TriggerHandler`**: Base trigger framework enforcing a one-trigger-per-object architecture, automatic context dispatching, recursion / loop control, and transaction-level bypass mechanisms.
- **`BypassManager`**: Zero-SOQL trigger bypass service combining programmatic transaction overrides with declarative `Trigger_Bypass__mdt` rules and optional Custom Permission scoping.
- **`FeatureFlag`**: Zero-SOQL feature toggle evaluator backed by `Feature_Flag__mdt` Custom Metadata and optional Custom Permission scoping with fail-closed defaults.
- **`SOQLBuilder`**: Fluent, type-safe dynamic SOQL query builder supporting security enforcement, user mode, row locking (`FOR UPDATE`), record counting (`COUNT()`), subqueries, bind variables, and automated ID list formatting.
- **`SObjectSelector`**: Abstract base selector class enforcing consistent field selection, default queries (`selectAll`, `selectById`, `selectMapById`), and default-field validation.
- **`SObjectUnitOfWork`**: Transaction manager coordinating ordered DML operations (inserts, External ID upserts, updates, deletes), parent-child relationship resolution, post-DML Platform Event publishing and email sending, and automatic rollback on failure.
- **`TestDataFactory`**: Centralized test data generator with sensible defaults, unique sequence tracking, and duplicate rule bypass.

---

## Quick Deploy

Deploy the framework directly to your Salesforce org without cloning the repository:

<a href="https://githubsfdeploy.herokuapp.com?owner=phatnt95&repo=salesforce-apex-framework&ref=main">
  <img alt="Deploy to Salesforce"
       src="https://raw.githubusercontent.com/afawcett/githubsfdeploy/master/deploy.png">
</a>

---

## Architecture

The framework decouples data reads, data writes, and trigger execution from business logic across triggers, handlers, services, and controllers:

```text
        ┌───────────────────────────────────────────┐
        │               Apex Trigger                │
        └─────────────────────┬─────────────────────┘
                              │
                              ▼
        ┌───────────────────────────────────────────┐
        │              TriggerHandler               │
        │  (Context Dispatch, Recursion & Bypass)   │
        └─────────────────────┬─────────────────────┘
                              │
                              ▼
        ┌───────────────────────────────────────────┐
        │   Controller / Invocable Flow / Service   │
        └─────────────────────┬─────────────────────┘
                              │
                              ▼
        ┌───────────────────────────────────────────┐
        │          Domain / Service Layer           │
        └─────────────────────┬─────────────────────┘
                              │
            ┌─────────────────┴─────────────────┐
            │ READ                              │ WRITE
            ▼                                   ▼
┌───────────────────────┐           ┌───────────────────────┐
│    SObjectSelector    │           │   SObjectUnitOfWork   │
└───────────┬───────────┘           └───────────┬───────────┘
            │                                   │
            ▼                                   ▼
┌───────────────────────┐           ┌───────────────────────┐
│      SOQLBuilder      │           │     Database DML      │
└───────────┬───────────┘           │  (Ordered & Atomic)   │
            │                       └───────────────────────┘
            ▼
┌───────────────────────┐
│     SOQL Database     │
│   (System/User Mode)  │
└───────────────────────┘
```

### Core Architecture Rules

1. **One Trigger per SObject**: Triggers contain zero business logic. They solely delegate execution to a dedicated handler extending `TriggerHandler` (e.g. `new AccountTriggerHandler().run();`).
2. **Reads go through a Selector**: Never place inline SOQL queries directly in service classes, triggers, or UI controllers. Always query through the dedicated `SObjectSelector`.
3. **Selectors compose via `SOQLBuilder`**: Selector query methods start with `newQueryBuilder()` and fluently construct queries, ensuring centralized security and field consistency.
4. **Writes go through `SObjectUnitOfWork`**: Coordinate inserts, updates, and deletes through Unit of Work. Call `commitWork()` at the transaction boundary rather than running scattered DML statements.

---

## Core Components

### TriggerHandler

`TriggerHandler` provides an enterprise-ready, virtual base class for implementing trigger logic. It eliminates boilerplate context routing (`Trigger.isInsert && Trigger.isBefore`), prevents infinite recursion loops, and provides an API to bypass handlers during data loads, batch apex, or tests.

#### 1. One-Trigger-Per-Object Definition (`AccountTrigger.trigger`)

Triggers remain clean, logic-less entry points that simply instantiate and invoke `.run()`:

```apex
/**
 * @description One-trigger-per-object implementation for Account SObject.
 * Contains no business logic; delegates execution immediately to AccountTriggerHandler.
 */
trigger AccountTrigger on Account(
    before insert,
    before update,
    before delete,
    after insert,
    after update,
    after delete,
    after undelete
) {
    new AccountTriggerHandler().run();
}
```

#### 2. Handler Implementation (`AccountTriggerHandler.cls`)

Extend `TriggerHandler` and override only the context methods your business logic requires. Context collections (`newList`, `oldList`, `newMap`, `oldMap`) are automatically populated:

```apex
/**
 * @description Handler class for AccountTrigger demonstrating the one-trigger-per-object pattern.
 * Coordinates before and after trigger events and delegates to service layer if necessary.
 */
public with sharing class AccountTriggerHandler extends TriggerHandler {
    /**
     * @description Orchestrates before insert logic for Account records.
     */
    protected override void beforeInsert() {
        // ...
    }

    /**
     * @description Orchestrates before update logic for Account records.
     */
    protected override void beforeUpdate() {
        // ...
    }

    /**
     * @description Orchestrates after insert logic for Account records.
     */
    protected override void afterInsert() {
        // ...
    }

    /**
     * @description Orchestrates after update logic for Account records.
     */
    protected override void afterUpdate() {
        // ...
    }
}
```

#### 3. Overridable Context Methods

| Method            | Trigger Context  | Description                                                  |
| :---------------- | :--------------- | :----------------------------------------------------------- |
| `beforeInsert()`  | `before insert`  | Update field values before saving to database                |
| `beforeUpdate()`  | `before update`  | Validate changes, compare with `oldMap` before saving        |
| `beforeDelete()`  | `before delete`  | Prevent record deletion or perform cleanup validations       |
| `afterInsert()`   | `after insert`   | Query related data, create child records with new parent IDs |
| `afterUpdate()`   | `after update`   | Cascading updates, asynchronous callouts, platform events    |
| `afterDelete()`   | `after delete`   | Cleanup child records or external system sync                |
| `afterUndelete()` | `after undelete` | Re-establish relationships after recycle bin restore         |

#### 4. Recursion & Loop Count Control

To protect against uncontrolled trigger recursion (e.g. workflows or processes re-firing updates), `TriggerHandler` tracks execution counts per handler and context across the transaction:

- **Default Limit**: 5 executions per context.
- **Custom Limit**: Call `setMaxLoopCount(Integer max)` in your handler constructor.
- **Exception**: Throws `TriggerHandler.TriggerHandlerException` if exceeded.

```apex
public with sharing class AccountTriggerHandler extends TriggerHandler {
    public AccountTriggerHandler() {
        // Enforce maximum 2 executions within a single transaction
        this.setMaxLoopCount(2);
    }
}
```

You can reset loop counts during test execution or between batch executions:

```apex
TriggerHandler.clearAllLoopCounts();
```

#### 5. Bypass Mechanism

Bypass specific triggers or all triggers in-flight without deactivating metadata. Ideal for high-volume data imports, batch migrations, or isolating unit tests:

```apex
// Bypass a specific handler
TriggerHandler.bypass('AccountTriggerHandler');

// Insert bulk data without running Account trigger logic
insert accountList;

// Check bypass status
Boolean bypassed = TriggerHandler.isBypassed('AccountTriggerHandler'); // true

// Reinstate the handler
TriggerHandler.clearBypass('AccountTriggerHandler');

// Or clear all active bypasses across the transaction
TriggerHandler.clearAllBypasses();
```

---

### BypassManager

`BypassManager` integrates directly with `TriggerHandler.validateRun()` to support both programmatic and declarative (`Trigger_Bypass__mdt`) trigger bypasses with zero SOQL queries:

```apex
// Check if a handler is bypassed (programmatically or via Trigger_Bypass__mdt)
if (BypassManager.isBypassed('AccountTriggerHandler')) {
    return;
}

// Programmatic bypasses (per-handler or global)
BypassManager.bypass('AccountTriggerHandler');
BypassManager.bypassAll();
BypassManager.clearAllBypasses();
```

- **Declarative Rules (`Trigger_Bypass__mdt`)**: Configure `Handler_Name__c`, `Is_Active__c`, `Bypass_All__c`, and optional `Custom_Permission__c` in Setup without code deployments.
- **Test Isolation**: Use `@TestVisible` helpers (`BypassManager.setTestBypassRecords(...)` and `BypassManager.setTestPermission(...)`) in unit tests.

---

### FeatureFlag

`FeatureFlag` evaluates declarative feature toggles (`Feature_Flag__mdt`) with zero SOQL queries and fail-closed defaults (`false` when missing, inactive, or lacking the required Custom Permission):

```apex
// Evaluate a feature flag in business logic
if (FeatureFlag.isEnabled('New_Lead_Routing')) {
    LeadRoutingService.route(newLeads);
}

// Evaluate all configured flags for the current user
Map<String, Boolean> allFlags = FeatureFlag.getAllFlags();
```

- **Permission-Scoped Rollouts**: Populate `Custom_Permission__c` on `Feature_Flag__mdt` to pilot features to specific Permission Sets or Profiles.
- **Test Isolation**: Use `@TestVisible` `FeatureFlag.setFlag('New_Lead_Routing', true)` in unit tests and `FeatureFlag.clearOverrides()` to reset.

---

### SOQLBuilder

`SOQLBuilder` offers a fluent, chainable API for building dynamic SOQL queries with compile-time safety and runtime security:

```apex
// 1. Fluent Query Construction
String query = new SOQLBuilder(Account.SObjectType)
    .selectFields(new List<String>{ 'Id', 'Name', 'Industry', 'AnnualRevenue' })
    .whereCondition('Industry = \'Technology\'')
    .orderBy('AnnualRevenue DESC NULLS LAST')
    .setLimit(50)
    .withUserMode()
    .build();

// 2. Direct Execution with Bind Variables
List<SObject> accounts = new SOQLBuilder(Account.SObjectType)
    .selectFields('Id, Name, Industry')
    .whereCondition('Industry = :targetIndustry')
    .bind('targetIndustry', 'Technology')
    .withUserMode()
    .execute();

// 3. Row Locking (FOR UPDATE) & Record Counting (COUNT())
List<SObject> lockedAccounts = new SOQLBuilder(Account.SObjectType)
    .selectFields('Id, Name')
    .whereCondition('Id IN :ids')
    .bind('ids', accountIds)
    .forUpdate()
    .execute();

Integer techCount = new SOQLBuilder(Account.SObjectType)
    .whereCondition('Industry = :targetIndustry')
    .bind('targetIndustry', 'Technology')
    .withUserMode()
    .executeCount();
```

#### Key Capabilities

- **Field Selection**: Single field (`selectField`), comma-separated strings (`selectFields('Id, Name')`), `List<String>`, `Set<String>`, and Field Sets (`Schema.FieldSet`).
- **Subqueries**: Add child relationship queries using `selectSubQuery(SOQLBuilder childBuilder)`.
- **Where Clauses**: Chainable `whereCondition(String condition)` joined automatically by `AND`.
- **Order, Pagination & Row Locking**: `orderBy(String)`, `setLimit(Integer)`, `setOffset(Integer)`, and `forUpdate()` (`FOR UPDATE`).
- **Record Counting**: `executeCount()` runs `SELECT COUNT()` with `WHERE` filters, bind variables, and `AccessLevel` (omitting `ORDER BY`, `LIMIT`, `OFFSET`, and `FOR UPDATE`).
- **Security & Access**: `withSecurityEnforced()` for `WITH SECURITY_ENFORCED`, or `withUserMode()` for `AccessLevel.USER_MODE`.
- **Bind Variables**: `bind(String key, Object value)` and `bind(Map<String, Object>)` executed with `Database.queryWithBinds`.
- **ID Formatting Helper**: `SOQLBuilder.formatIds(Set<Id> ids)` safely formats ID collections into valid SOQL expressions (`'('001...', '001...')'`).
- **Input Sanitization**: `SOQLBuilder.sanitize(String input)` escapes single quotes to safeguard against SOQL injection.

---

### SObjectSelector

`SObjectSelector` is the abstract base class for all object-specific query selectors. Subclasses declare their target SObject type and default fields, while inheriting standard query capabilities.

#### Usage Example (`AccountSelector.cls`)

```apex
/**
 * @description Selector class for the Account SObject.
 *              All queries are built via SOQLBuilder (through SObjectSelector.newQueryBuilder()).
 */
public with sharing class AccountSelector extends SObjectSelector {
    /**
     * Returns the SObjectType managed by this selector.
     * @return Schema.SObjectType
     */
    public override Schema.SObjectType getSObjectType() {
        return Account.SObjectType;
    }

    /**
     * Returns the default fields queried by this selector.
     * @return List<String>
     */
    public override List<String> getDefaultFields() {
        return new List<String>{ 'Id', 'Name', 'Industry', 'Type', 'OwnerId' };
    }
}
```

#### Inherited Methods

- **`selectAll()`**: Queries all records using the default fields.
- **`selectById(Set<Id> ids)`**: Queries records matching the provided set of IDs.
- **`selectMapById(Set<Id> ids)`**: Queries records matching the provided set of IDs and returns `Map<Id, SObject>` (returns an empty map with 0 SOQL queries if `null` or empty).
- **`newQueryBuilder()`**: Instantiates a pre-configured `SOQLBuilder` loaded with default fields and SObject name.
- **Default Field Validation**: Automatically verifies on invocation that `getDefaultFields()` contains at least one field and includes `'Id'`.

---

### SObjectUnitOfWork

`SObjectUnitOfWork` implements the Unit of Work design pattern to manage database transactions. It enforces proper execution order, automatically resolves parent-child relationships, and handles transaction rollbacks:

```apex
// Define execution dependency order: Parent first, then Child
SObjectUnitOfWork uow = new SObjectUnitOfWork(new List<Schema.SObjectType>{
    Account.SObjectType,
    Contact.SObjectType
});

// Create records
Account acc = new Account(Name = 'Acme Corp');
Contact con = new Contact(LastName = 'Smith');

// Register new parent
uow.registerNew(acc);

// Register child and link to parent before insert
uow.registerNew(con, Contact.AccountId, acc);

// Register External ID upsert, post-commit Platform Event, and post-commit email
uow.registerUpsert(extAccount, Account.External_Id__c);
uow.registerPublish(new Account_Sync__e(Status__c = 'Synced'));
uow.registerEmail(notificationEmail);

// Commit all work in a single transaction
uow.commitWork();
```

#### Transaction Flow

1. **Dependency Order Execution**: Inserts, External ID upserts (`registerUpsert`), and updates proceed strictly in the order specified in the constructor (e.g. `Account` then `Contact`).
2. **Relationship Resolution**: Automatically assigns parent record IDs to child lookup fields before child records are inserted.
3. **Reverse-Order Deletions**: Deletions execute in reverse dependency order (child before parent) to prevent foreign key errors.
4. **Post-DML Event & Email Dispatch**: Registered Platform Events (`registerPublish`) and emails (`registerEmail`) are only dispatched after all DML operations succeed.
5. **Atomic Rollback**: If any DML statement fails, `commitWork()` rolls back to the initial `Savepoint` and re-throws the exception without publishing events or sending emails.

---

### TestDataFactory

`TestDataFactory` provides centralized, consistent test data generation with built-in protections against duplicate rules and picklist validation issues:

```apex
// Insert 1 Account
Account acc = TestDataFactory.createAccount(true);

// Build 3 Contacts linked to the Account (in memory)
List<Contact> contacts = TestDataFactory.createContacts(3, acc.Id, false);

// Create Cases and Leads
Case singleCase = TestDataFactory.createCase(acc.Id, true);
List<Lead> leads = TestDataFactory.createLeads(5, true);
```

#### Factory Highlights

- **Safe Insertion**: Uses `Database.DMLOptions` with `duplicateRuleHeader.allowSave = true` to prevent test failures caused by active duplicate rules.
- **Sequence Generators**: Employs static sequence counters (`accountSequence`, `contactSequence`, etc.) so multiple factory calls within the same transaction generate unique names and emails.
- **Clean Standards**: Avoids hardcoding strict picklist fields (such as State & Country codes) that could fail in customized orgs.

---

## Project Structure

```text
salesforce-apex-framework/
├── force-app/
│   └── main/default/
│       ├── classes/
│       │   ├── Core Framework
│       │   │   ├── BypassManager.cls
│       │   │   ├── BypassManagerTest.cls
│       │   │   ├── FeatureFlag.cls
│       │   │   ├── FeatureFlagTest.cls
│       │   │   ├── TriggerHandler.cls
│       │   │   ├── TriggerHandlerTest.cls
│       │   │   ├── SOQLBuilder.cls
│       │   │   ├── SOQLBuilderTest.cls
│       │   │   ├── SObjectSelector.cls
│       │   │   ├── SObjectSelectorTest.cls
│       │   │   ├── SObjectUnitOfWork.cls
│       │   │   └── SObjectUnitOfWorkTest.cls
│       │   │
│       │   └── Test Utilities
│       │       └── TestDataFactory.cls
│       └── objects/
│           ├── Feature_Flag__mdt/
│           └── Trigger_Bypass__mdt/
│
├── manifest/
│   └── package.xml
├── config/
│   └── project-scratch-def.json
├── sfdx-project.json
├── package.json
└── README.md
```

---

## Design Principles

### 1. Separation of Concerns

- **Trigger Orchestration & Recursion Control** belongs exclusively to `TriggerHandler`.
- **Business Rules** reside in Services and Domain classes.
- **Data Retrieval** belongs exclusively to `SObjectSelector`.
- **SOQL String Construction** is delegated to `SOQLBuilder`.
- **DML Persistence & Transactions** belong to `SObjectUnitOfWork`.

### 2. Consistency & Reusability

- **One Trigger Per Object**: Eliminates non-deterministic execution orders and messy, scattered trigger files.
- **Canonical Selectors**: Every SObject has one dedicated selector class. This eliminates duplicate query logic, avoids missing fields, and simplifies query maintenance across the application.

### 3. Enterprise Security

`SOQLBuilder` simplifies compliance with Salesforce security review standards by natively supporting:

- `withSecurityEnforced()` for field- and object-level read permissions.
- `withUserMode()` for `AccessLevel.USER_MODE` query enforcement.
- Strict sanitization to eliminate dynamic SOQL injection vulnerabilities.

---

## Testing

The framework achieves **100% test pass rate** with thorough assertions and edge case validation:

- Context dispatching, recursion limits, and bypass validation via `TriggerHandlerTest`.
- Query construction, field concatenation, sanitization, and bind parameter execution.
- Base selector validation (null checks, missing `Id` field detection, empty ID sets).
- Unit of Work transactional rollback, dirty-state validation, and relationship linking.
- Duplicate-safe test record creation via `TestDataFactory`.

### Run All Tests via CLI

```bash
sf apex run test \
    --tests TriggerHandlerTest \
    --tests BypassManagerTest \
    --tests FeatureFlagTest \
    --tests SObjectUnitOfWorkTest \
    --tests SOQLBuilderTest \
    --tests SObjectSelectorTest \
    --wait 10 \
    --result-format human
```

---

## Salesforce CLI Commands

### 1. Authenticate with your Org

```bash
sf org login web --alias my-org
```

### 2. Deploy Using Manifest

```bash
sf project deploy start \
    --manifest manifest/package.xml \
    --target-org my-org
```

### 3. Deploy and Run Local Tests

```bash
sf project deploy start \
    --manifest manifest/package.xml \
    --target-org my-org \
    --test-level RunLocalTests
```

### 4. Deploy Entire Source

```bash
sf project deploy start \
    --source-dir force-app \
    --target-org my-org
```

---

## AI Coding Agent Integration

This framework is built to integrate with AI-assisted development tools and Autonomous Coding Agents.

Agents adhering to the framework will consistently generate compliant code:

- **Trigger Development**: Agents must follow the one-trigger-per-object pattern, keeping triggers logic-less and delegating all execution to classes extending `TriggerHandler`.
- **Query Generation**: Agents are instructed to extend `SObjectSelector` and use `SOQLBuilder` rather than writing inline SOQL queries.
- **DML Operations**: Agents register mutations with `SObjectUnitOfWork` rather than calling standalone `insert` or `update` statements.
- **Test Creation**: Agents leverage `TestDataFactory` for clean, reliable mock data without triggering validation rule or duplicate rule errors.

---

## License

This project is licensed under the [MIT License](LICENSE).
