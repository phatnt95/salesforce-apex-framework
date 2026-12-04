/**
 * @description       : Unit of Work implementation coordinating ordered DML operations,
 *                      parent-child relationship resolution, configurable AccessLevel, and Savepoint rollback.
 * @author            : PHAT NGUYEN
 * @group             : Unit of Work
 * @last modified on  : 2026-12-04
 * @last modified by  : PHAT NGUYEN
 **/
public inherited sharing class SObjectUnitOfWork {
    public class UnitOfWorkException extends Exception {
    }
    private List<Schema.SObjectType> sObjectTypes;
    private System.AccessLevel accessLevel;
    private Map<Schema.SObjectType, List<SObject>> newRecordsListMap;
    private Map<Schema.SObjectType, Map<Id, SObject>> dirtyRecordsMapMap;
    private Map<Schema.SObjectType, Map<Id, SObject>> deletedRecordsMapMap;
    private Map<Schema.SObjectType, Map<Schema.SObjectField, List<SObject>>> upsertRecordsMap;
    private Map<Schema.SObjectType, List<Relationship>> relationshipsMap;
    private List<SObject> publishList;
    private List<Messaging.SingleEmailMessage> emailList;
    /**
     * Constructor to initialize the Unit of Work with a list of SObjectTypes in execution dependency order.
     * Defaults to System.AccessLevel.SYSTEM_MODE for backward compatibility.
     * For example: new List<SObjectType>{ Account.SObjectType, Contact.SObjectType, Opportunity.SObjectType }
     *
     * @param sObjectTypes List of SObjectTypes in the order they should be inserted.
     */
    public SObjectUnitOfWork(List<Schema.SObjectType> sObjectTypes) {
        this(sObjectTypes, System.AccessLevel.SYSTEM_MODE);
    }

    /**
     * Constructor to initialize the Unit of Work with SObjectTypes and an explicit AccessLevel.
     *
     * @param sObjectTypes List of SObjectTypes in execution dependency order.
     * @param accessLevel DML access level (SYSTEM_MODE or USER_MODE).
     */
    public SObjectUnitOfWork(
        List<Schema.SObjectType> sObjectTypes,
        System.AccessLevel accessLevel
    ) {
        if (sObjectTypes == null || sObjectTypes.isEmpty()) {
            throw new UnitOfWorkException(
                'SObjectTypes list cannot be null or empty.'
            );
        }
        if (accessLevel == null) {
            throw new UnitOfWorkException('AccessLevel cannot be null.');
        }

        this.sObjectTypes = sObjectTypes;
        this.accessLevel = accessLevel;
        this.newRecordsListMap = new Map<Schema.SObjectType, List<SObject>>();
        this.dirtyRecordsMapMap = new Map<Schema.SObjectType, Map<Id, SObject>>();
        this.deletedRecordsMapMap = new Map<Schema.SObjectType, Map<Id, SObject>>();
        this.upsertRecordsMap = new Map<Schema.SObjectType, Map<Schema.SObjectField, List<SObject>>>();
        this.relationshipsMap = new Map<Schema.SObjectType, List<Relationship>>();
        this.publishList = new List<SObject>();
        this.emailList = new List<Messaging.SingleEmailMessage>();
        for (Schema.SObjectType sObjectType : sObjectTypes) {
            this.newRecordsListMap.put(sObjectType, new List<SObject>());
            this.dirtyRecordsMapMap.put(sObjectType, new Map<Id, SObject>());
            this.deletedRecordsMapMap.put(sObjectType, new Map<Id, SObject>());
            this.upsertRecordsMap.put(
                sObjectType,
                new Map<Schema.SObjectField, List<SObject>>()
            );
            this.relationshipsMap.put(sObjectType, new List<Relationship>());
        }
    }

    /**
     * Configures this Unit of Work instance to execute DML in System.AccessLevel.USER_MODE.
     * @return SObjectUnitOfWork Fluent reference to this instance.
     */
    public SObjectUnitOfWork withUserMode() {
        this.accessLevel = System.AccessLevel.USER_MODE;
        return this;
    }
    /**
     * Registers a new record to be inserted.
     */
    public void registerNew(SObject record) {
        if (record == null) {
            return;
        }
        Schema.SObjectType sObjectType = record.getSObjectType();
        validateSObjectType(sObjectType);
        this.newRecordsListMap.get(sObjectType).add(record);
    }
    /**
     * Registers a new record to be inserted and links its parent lookup relationship.
     */
    public void registerNew(
        SObject record,
        Schema.SObjectField relatedToField,
        SObject relatedTo
    ) {
        registerNew(record);
        registerRelationship(record, relatedToField, relatedTo);
    }
    /**
     * Registers an existing record to be updated.
     */
    public void registerDirty(SObject record) {
        if (record == null) {
            return;
        }
        Schema.SObjectType sObjectType = record.getSObjectType();
        validateSObjectType(sObjectType);
        if (record.Id == null) {
            throw new UnitOfWorkException(
                'Cannot register a dirty record without an ID.'
            );
        }
        this.dirtyRecordsMapMap.get(sObjectType).put(record.Id, record);
    }
    /**
     * Registers a list of existing records to be updated.
     */
    public void registerDirty(List<SObject> records) {
        if (records == null) {
            return;
        }
        for (SObject record : records) {
            registerDirty(record);
        }
    }
    /**
     * Registers an existing record to be deleted.
     */
    public void registerDelete(SObject record) {
        if (record == null) {
            return;
        }
        Schema.SObjectType sObjectType = record.getSObjectType();
        validateSObjectType(sObjectType);
        if (record.Id == null) {
            throw new UnitOfWorkException(
                'Cannot register a record for deletion without an ID.'
            );
        }
        this.deletedRecordsMapMap.get(sObjectType).put(record.Id, record);
    }
    /**
     * Registers a list of existing records to be deleted.
     */
    public void registerDelete(List<SObject> records) {
        if (records == null) {
            return;
        }
        for (SObject record : records) {
            registerDelete(record);
        }
    }
    /**
     * Registers a record to be upserted using the specified External ID or ID lookup field.
     *
     * @param record SObject record to upsert.
     * @param externalIdField External ID or ID lookup field on the record's SObjectType.
     */
    public void registerUpsert(
        SObject record,
        Schema.SObjectField externalIdField
    ) {
        if (record == null) {
            return;
        }
        if (externalIdField == null) {
            throw new UnitOfWorkException('External ID field cannot be null.');
        }
        Schema.SObjectType sObjectType = record.getSObjectType();
        validateSObjectType(sObjectType);

        Schema.DescribeFieldResult dfr = externalIdField.getDescribe();
        Schema.SObjectField targetField = sObjectType.getDescribe()
            .fields.getMap()
            .get(dfr.getName().toLowerCase());
        if (targetField != externalIdField) {
            throw new UnitOfWorkException(
                'External ID field ' +
                    dfr.getName() +
                    ' does not belong to ' +
                    sObjectType.getDescribe().getName() +
                    '.'
            );
        }
        if (!dfr.isExternalId() && !dfr.isIdLookup()) {
            throw new UnitOfWorkException(
                'Field ' +
                    dfr.getName() +
                    ' on ' +
                    sObjectType.getDescribe().getName() +
                    ' is not an External ID or ID lookup field.'
            );
        }

        Map<Schema.SObjectField, List<SObject>> fieldToRecords = this.upsertRecordsMap.get(
            sObjectType
        );
        if (!fieldToRecords.containsKey(externalIdField)) {
            fieldToRecords.put(externalIdField, new List<SObject>());
        }
        fieldToRecords.get(externalIdField).add(record);
    }
    /**
     * Registers a list of records to be upserted using the specified External ID or ID lookup field.
     *
     * @param records List of SObject records to upsert.
     * @param externalIdField External ID or ID lookup field on the records' SObjectType.
     */
    public void registerUpsert(
        List<SObject> records,
        Schema.SObjectField externalIdField
    ) {
        if (records == null) {
            return;
        }
        for (SObject record : records) {
            registerUpsert(record, externalIdField);
        }
    }
    /**
     * Registers a Platform Event record to be published after all DML operations succeed.
     *
     * @param platformEvent Platform Event SObject (*__e) to publish.
     */
    public void registerPublish(SObject platformEvent) {
        if (platformEvent == null) {
            return;
        }
        String sObjectName = platformEvent.getSObjectType()
            .getDescribe()
            .getName();
        if (!sObjectName.endsWith('__e')) {
            throw new UnitOfWorkException(
                'SObjectType ' + sObjectName + ' is not a Platform Event (__e).'
            );
        }
        this.publishList.add(platformEvent);
    }
    /**
     * Registers a list of Platform Event records to be published after all DML operations succeed.
     *
     * @param platformEvents List of Platform Event SObjects (*__e) to publish.
     */
    public void registerPublish(List<SObject> platformEvents) {
        if (platformEvents == null) {
            return;
        }
        for (SObject platformEvent : platformEvents) {
            registerPublish(platformEvent);
        }
    }
    /**
     * Registers an email message to be sent after all DML operations succeed.
     *
     * @param email SingleEmailMessage to send post-commit.
     */
    public void registerEmail(Messaging.SingleEmailMessage email) {
        if (email == null) {
            return;
        }
        this.emailList.add(email);
    }
    /**
     * Registers a list of email messages to be sent after all DML operations succeed.
     *
     * @param emails List of SingleEmailMessage instances to send post-commit.
     */
    public void registerEmail(List<Messaging.SingleEmailMessage> emails) {
        if (emails == null) {
            return;
        }
        for (Messaging.SingleEmailMessage email : emails) {
            registerEmail(email);
        }
    }
    /**
     * Registers a relationship lookup relationship between two records.
     */
    public void registerRelationship(
        SObject record,
        Schema.SObjectField relatedToField,
        SObject relatedTo
    ) {
        if (record == null || relatedTo == null) {
            return;
        }
        Schema.SObjectType childType = record.getSObjectType();
        validateSObjectType(childType);
        Schema.SObjectType parentType = relatedTo.getSObjectType();
        validateSObjectType(parentType);

        this.relationshipsMap.get(childType)
            .add(new Relationship(record, relatedToField, relatedTo));
    }
    /**
     * Clears all registered records, relationships, events, and emails.
     */
    public void clear() {
        for (Schema.SObjectType sObjectType : sObjectTypes) {
            this.newRecordsListMap.get(sObjectType).clear();
            this.dirtyRecordsMapMap.get(sObjectType).clear();
            this.deletedRecordsMapMap.get(sObjectType).clear();
            this.upsertRecordsMap.get(sObjectType).clear();
            this.relationshipsMap.get(sObjectType).clear();
        }
        this.publishList.clear();
        this.emailList.clear();
    }
    /**
     * Commits all registered changes (inserts, upserts, updates, deletes) in order of SObjectTypes
     * in a transaction, then publishes Platform Events and sends emails on success.
     */
    public void commitWork() {
        Savepoint sp = Database.setSavepoint();
        try {
            // 1. Process inserts, upserts, and updates in defined order
            for (Schema.SObjectType sObjectType : sObjectTypes) {
                // Resolve relationships for child records of this SObjectType
                for (
                    Relationship rel : this.relationshipsMap.get(sObjectType)
                ) {
                    rel.resolve();
                }

                // Perform inserts
                List<SObject> inserts = this.newRecordsListMap.get(sObjectType);
                if (!inserts.isEmpty()) {
                    Database.insert(inserts, this.accessLevel);
                }

                // Perform upserts grouped by External ID field
                Map<Schema.SObjectField, List<SObject>> upsertsByField = this.upsertRecordsMap.get(
                    sObjectType
                );
                for (Schema.SObjectField extIdField : upsertsByField.keySet()) {
                    List<SObject> upserts = upsertsByField.get(extIdField);
                    if (!upserts.isEmpty()) {
                        Database.upsert(
                            upserts,
                            extIdField,
                            true,
                            this.accessLevel
                        );
                    }
                }

                // Perform updates
                List<SObject> updates = this.dirtyRecordsMapMap.get(sObjectType)
                    .values();
                if (!updates.isEmpty()) {
                    Database.update(updates, this.accessLevel);
                }
            }
            // 2. Process deletes in reverse order (child-to-parent)
            for (Integer i = sObjectTypes.size() - 1; i >= 0; i--) {
                Schema.SObjectType sObjectType = sObjectTypes.get(i);
                List<SObject> deletes = this.deletedRecordsMapMap.get(
                        sObjectType
                    )
                    .values();
                if (!deletes.isEmpty()) {
                    Database.delete(deletes, this.accessLevel);
                }
            }
            // 3. Publish Platform Events after all DML succeeds
            if (!this.publishList.isEmpty()) {
                List<Database.SaveResult> publishResults = EventBus.publish(
                    this.publishList
                );
                for (Database.SaveResult sr : publishResults) {
                    if (!sr.isSuccess()) {
                        String errMsg = sr.getErrors().isEmpty()
                            ? 'Unknown Platform Event publish failure.'
                            : sr.getErrors()[0].getMessage();
                        throw new UnitOfWorkException(
                            'Failed to publish Platform Event: ' + errMsg
                        );
                    }
                }
            }
            // 4. Send emails after all DML succeeds
            if (!this.emailList.isEmpty()) {
                Messaging.sendEmail(this.emailList, false);
            }
        } catch (Exception e) {
            Database.rollback(sp);
            throw e;
        }
    }
    private void validateSObjectType(Schema.SObjectType sObjectType) {
        if (!this.newRecordsListMap.containsKey(sObjectType)) {
            throw new UnitOfWorkException(
                'SObjectType ' +
                    sObjectType.getDescribe().getName() +
                    ' is not registered in this Unit of Work. ' +
                    'Please pass it into the constructor to define its execution order.'
            );
        }
    }
    /**
     * Class to hold relationship linkages to be resolved during commitWork.
     */
    private class Relationship {
        public SObject record;
        public Schema.SObjectField relatedToField;
        public SObject relatedTo;
        public Relationship(
            SObject record,
            Schema.SObjectField relatedToField,
            SObject relatedTo
        ) {
            this.record = record;
            this.relatedToField = relatedToField;
            this.relatedTo = relatedTo;
        }
        public void resolve() {
            if (this.relatedTo.Id == null) {
                throw new UnitOfWorkException(
                    'Parent record does not have an ID. Ensure the parent SObjectType is registered before the child SObjectType in the Unit of Work constructor.'
                );
            }
            this.record.put(this.relatedToField, this.relatedTo.Id);
        }
    }
}
