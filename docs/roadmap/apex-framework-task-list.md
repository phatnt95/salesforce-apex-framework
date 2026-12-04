# Apex Framework Enhancement Task List (Prioritized)

## High Priority (Core Enterprise Pillars)

- [x] **#1 Observability, Structured Logging & Error Handling (`Logger` + `AppException`)** — _Completed & Extracted to `salesforce-apex-logger`_
    - [x] Buffered, fluent `Logger` (`debug`, `info`, `warn`, `error`, `logException`)
    - [x] Platform Event publishing so logs survive `Savepoint` / `Database.rollback`
    - [x] Persistent log storage (`App_Log__c`) & subscriber trigger (`LogEventTrigger` + `LogEventTriggerHandler`)
    - [x] Base `AppException` & safe UI error helper (`AuraErrorHelper`)
- [x] **#2 Declarative Bypass & Feature Flags (`BypassManager` / `FeatureFlag`)**
    - [x] Custom Permission & Custom Metadata Type (`Trigger_Bypass__mdt` / `Feature_Flag__mdt`) checks in `TriggerHandler` with transaction-level static cache
- [ ] **#3 HTTP Callout / Integration Client (`RestClient`)**
    - [ ] Fluent `callout:<NamedCredential>` builder, headers, query params, timeouts, JSON serialization/deserialization, status validation, and retry/backoff helper
- [ ] **#4 Async Processing Base (`QueueableJob` + `QueryLocator` Support)**
    - [ ] Abstract `QueueableJob` (`Queueable` + `System.Finalizer`) with safe chaining & error logging
    - [ ] `getQueryLocator()` on `SOQLBuilder` / `SObjectSelector` for Batch Apex

## Medium Priority (Productivity, Core Enhancements & Testability)

- [ ] **#5 Unit Testing & Mocking Helpers (`StubBuilder` + `HttpMock`)**
    - [ ] `@isTest` `System.StubProvider` builder for mocking `SObjectSelector` / `RestClient`
    - [ ] `@isTest` `HttpCalloutMock` builder for multi-endpoint/status callout tests
- [x] **#6 Core Class Enhancements**
    - [x] `SObjectUnitOfWork`: `registerPublish(SObject)`, `registerEmail(...)`, `registerUpsert(SObject, SObjectField)`
    - [x] `SOQLBuilder` / `SObjectSelector`: `forUpdate()`, `executeCount()`, `selectMapById(Set<Id>)`
- [ ] **#7 Trigger Change-Detection Helpers**
    - [ ] `getChangedRecords(SObjectField)` / `hasChanged(SObject, SObjectField)` in `TriggerHandler`
- [ ] **#8 Collection & Schema Utilities (`CollectionUtils` / `SchemaUtils`)**
    - [ ] `pluckIds`, `pluckStrings`, `groupById`, `indexById`, `chunk`
    - [ ] Transaction-cached `getRecordTypeId(SObjectType, String)` & `getDescribe(SObjectType)`

## Low Priority (Situational / Nice-to-Have)

- [ ] **#9 Email & Notification Service (`NotificationService`)**
- [ ] **#10 LWC / `@AuraEnabled` Response Envelope (`AuraResult`)**
- [ ] **#11 Date / BusinessHours / String Utilities**
