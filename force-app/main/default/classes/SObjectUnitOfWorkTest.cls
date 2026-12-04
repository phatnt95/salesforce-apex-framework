/**
 * @description       :
 * @author            : PHAT NGUYEN
 * @group             :
 * @last modified on  : 07-03-2026
 * @last modified by  : PHAT NGUYEN
 **/
@isTest
private class SObjectUnitOfWorkTest {
    @isTest
    static void testNewRecordsWithRelationships() {
        // Define SObjectTypes in order of execution
        List<Schema.SObjectType> types = new List<Schema.SObjectType>{
            Account.SObjectType,
            Contact.SObjectType
        };
        SObjectUnitOfWork uow = new SObjectUnitOfWork(types);
        // 1. Create records
        Account parentAcc = TestDataFactory.createAccount(false);
        Contact childCon1 = TestDataFactory.createContact(null, false);
        Contact childCon2 = TestDataFactory.createContact(null, false);
        // 2. Register
        uow.registerNew(parentAcc);

        // Register new with relationship link
        uow.registerNew(childCon1, Contact.AccountId, parentAcc);

        // Or register separately and link relationship
        uow.registerNew(childCon2);
        uow.registerRelationship(childCon2, Contact.AccountId, parentAcc);
        // 3. Commit Work
        Test.startTest();
        uow.commitWork();
        Test.stopTest();
        // 4. Verify database state
        List<Account> accounts = [
            SELECT Id, Name
            FROM Account
            WHERE Id = :parentAcc.Id
        ];
        System.assertEquals(1, accounts.size(), 'Account should be inserted');

        List<Contact> contacts = [
            SELECT Id, FirstName, LastName, AccountId
            FROM Contact
            WHERE AccountId = :accounts[0].Id
        ];
        System.assertEquals(
            2,
            contacts.size(),
            'Two contacts should be inserted and linked to parent Account'
        );
    }
    @isTest
    static void testDirtyRecords() {
        // Create initial data
        Account acc = TestDataFactory.createAccount(true);
        List<Schema.SObjectType> types = new List<Schema.SObjectType>{
            Account.SObjectType
        };
        SObjectUnitOfWork uow = new SObjectUnitOfWork(types);
        // Modify and register dirty
        acc.Name = 'Updated Name';
        uow.registerDirty(acc);
        Test.startTest();
        uow.commitWork();
        Test.stopTest();
        // Verify update
        Account updatedAcc = [SELECT Id, Name FROM Account WHERE Id = :acc.Id];
        System.assertEquals(
            'Updated Name',
            updatedAcc.Name,
            'Account name should be updated'
        );
    }
    @isTest
    static void testDeleteRecords() {
        // Create initial data
        Account acc = TestDataFactory.createAccount(true);
        List<Schema.SObjectType> types = new List<Schema.SObjectType>{
            Account.SObjectType
        };
        SObjectUnitOfWork uow = new SObjectUnitOfWork(types);
        // Register for deletion
        uow.registerDelete(acc);
        Test.startTest();
        uow.commitWork();
        Test.stopTest();
        // Verify deletion
        List<Account> accounts = [SELECT Id FROM Account WHERE Id = :acc.Id];
        System.assertEquals(0, accounts.size(), 'Account should be deleted');
    }
    @isTest
    static void testTransactionRollbackOnFailure() {
        List<Schema.SObjectType> types = new List<Schema.SObjectType>{
            Account.SObjectType,
            Contact.SObjectType
        };
        SObjectUnitOfWork uow = new SObjectUnitOfWork(types);
        // Register valid Account
        Account acc = TestDataFactory.createAccount(false);
        acc.Name = 'Rollback Account';
        uow.registerNew(acc);
        // Register invalid Contact (LastName is a required field on Contact)
        Contact invalidCon = TestDataFactory.createContact(null, false);
        invalidCon.LastName = null;
        uow.registerNew(invalidCon, Contact.AccountId, acc);
        Boolean exceptionThrown = false;
        Test.startTest();
        try {
            uow.commitWork();
        } catch (DmlException e) {
            exceptionThrown = true;
        }
        Test.stopTest();
        System.assert(
            exceptionThrown,
            'A DMLException should have been thrown'
        );
        // Verify that the entire transaction was rolled back and no Account was created
        List<Account> accounts = [
            SELECT Id
            FROM Account
            WHERE Name = 'Rollback Account'
        ];
        System.assertEquals(
            0,
            accounts.size(),
            'Account creation should be rolled back'
        );
    }
    @isTest
    static void testUnregisteredSObjectTypeException() {
        // Initialize with only Account
        List<Schema.SObjectType> types = new List<Schema.SObjectType>{
            Account.SObjectType
        };
        SObjectUnitOfWork uow = new SObjectUnitOfWork(types);
        // Try registering a Contact, which is unregistered
        Contact con = TestDataFactory.createContact(null, false);

        Boolean exceptionThrown = false;
        try {
            uow.registerNew(con);
        } catch (SObjectUnitOfWork.UnitOfWorkException e) {
            exceptionThrown = true;
            System.assert(
                e.getMessage().contains('Contact is not registered'),
                'Exception message should mention the unregistered object'
            );
        }
        System.assert(
            exceptionThrown,
            'UnitOfWorkException should have been thrown'
        );
    }
    @isTest
    static void testMissingIdOnDirtyRegister() {
        List<Schema.SObjectType> types = new List<Schema.SObjectType>{
            Account.SObjectType
        };
        SObjectUnitOfWork uow = new SObjectUnitOfWork(types);
        // Account record without an Id
        Account acc = TestDataFactory.createAccount(false);
        Boolean exceptionThrown = false;
        try {
            uow.registerDirty(acc);
        } catch (SObjectUnitOfWork.UnitOfWorkException e) {
            exceptionThrown = true;
            System.assert(
                e.getMessage()
                    .contains('Cannot register a dirty record without an ID'),
                'Exception message should warn about missing ID'
            );
        }
        System.assert(
            exceptionThrown,
            'UnitOfWorkException should have been thrown'
        );
    }

    @isTest
    static void testBulk200PlusRecords() {
        List<Schema.SObjectType> types = new List<Schema.SObjectType>{
            Account.SObjectType,
            Contact.SObjectType
        };
        SObjectUnitOfWork uow = new SObjectUnitOfWork(types);

        List<Account> accounts = TestDataFactory.createAccounts(205, false);
        for (Account acc : accounts) {
            uow.registerNew(acc);
            Contact con = TestDataFactory.createContact(null, false);
            uow.registerNew(con, Contact.AccountId, acc);
        }

        Test.startTest();
        uow.commitWork();
        Test.stopTest();

        Integer accCount = [SELECT COUNT() FROM Account WHERE Id IN :accounts];
        Integer conCount = [
            SELECT COUNT()
            FROM Contact
            WHERE AccountId IN :accounts
        ];
        System.assertEquals(
            205,
            accCount,
            'All 205 Accounts should be inserted.'
        );
        System.assertEquals(
            205,
            conCount,
            'All 205 Contacts should be inserted and linked.'
        );
    }

    @isTest
    static void testAccessLevelAndWithUserMode() {
        List<Schema.SObjectType> types = new List<Schema.SObjectType>{
            Account.SObjectType
        };

        Boolean nullAccessLevelFailed = false;
        try {
            new SObjectUnitOfWork(types, null);
        } catch (SObjectUnitOfWork.UnitOfWorkException e) {
            nullAccessLevelFailed = true;
        }
        System.assert(
            nullAccessLevelFailed,
            'Null AccessLevel should throw UnitOfWorkException.'
        );

        SObjectUnitOfWork fluentUow = new SObjectUnitOfWork(types)
            .withUserMode();
        Account validAcc = TestDataFactory.createAccount(false);
        fluentUow.registerNew(validAcc);
        fluentUow.commitWork();
        System.assertNotEquals(
            null,
            validAcc.Id,
            'Fluent withUserMode() should insert record for authorized user.'
        );

        List<Profile> minProfiles = [
            SELECT Id
            FROM Profile
            WHERE Name = 'Minimum Access - Salesforce'
            LIMIT 1
        ];
        if (!minProfiles.isEmpty()) {
            User restrictedUser = new User(
                FirstName = 'Uow',
                LastName = 'Restricted',
                Alias = 'uowrst',
                Email = 'uow.restricted.' +
                    System.currentTimeMillis() +
                    '@example.com',
                Username = 'uow.restricted.' +
                    System.currentTimeMillis() +
                    '@example.com',
                EmailEncodingKey = 'UTF-8',
                LanguageLocaleKey = 'en_US',
                LocaleSidKey = 'en_US',
                TimeZoneSidKey = 'America/Los_Angeles',
                ProfileId = minProfiles[0].Id
            );

            Test.startTest();
            System.runAs(restrictedUser) {
                SObjectUnitOfWork userModeUow = new SObjectUnitOfWork(
                    types,
                    System.AccessLevel.USER_MODE
                );
                userModeUow.registerNew(
                    new Account(Name = 'Unauthorized Account')
                );
                Boolean dmlBlocked = false;
                try {
                    userModeUow.commitWork();
                } catch (DmlException ex) {
                    dmlBlocked = true;
                }
                System.assert(
                    dmlBlocked,
                    'USER_MODE DML should be blocked for Minimum Access user.'
                );
            }
            Test.stopTest();
        }
    }

    @isTest
    static void testRegisterUpsert_positiveAndUserMode() {
        Account existingAcc = TestDataFactory.createAccount(true);
        existingAcc.Name = 'Upserted Existing Account';
        Account newAcc = TestDataFactory.createAccount(false);
        newAcc.Name = 'Upserted New Account';

        List<Schema.SObjectType> types = new List<Schema.SObjectType>{
            Account.SObjectType
        };
        SObjectUnitOfWork uow = new SObjectUnitOfWork(types);
        uow.registerUpsert(existingAcc, Account.Id);
        uow.registerUpsert(new List<SObject>{ newAcc }, Account.Id);
        uow.registerUpsert((SObject) null, Account.Id);
        uow.registerUpsert((List<SObject>) null, Account.Id);

        Test.startTest();
        uow.commitWork();
        Test.stopTest();

        Account reloadedExisting = [
            SELECT Id, Name
            FROM Account
            WHERE Id = :existingAcc.Id
        ];
        System.assertEquals(
            'Upserted Existing Account',
            reloadedExisting.Name,
            'Existing Account should be updated by upsert.'
        );
        System.assertNotEquals(
            null,
            newAcc.Id,
            'New Account should be inserted by upsert.'
        );

        List<Profile> minProfiles = [
            SELECT Id
            FROM Profile
            WHERE Name = 'Minimum Access - Salesforce'
            LIMIT 1
        ];
        if (!minProfiles.isEmpty()) {
            User restrictedUser = new User(
                FirstName = 'UowUpsert',
                LastName = 'Restricted',
                Alias = 'uowups',
                Email = 'uow.upsert.restricted.' +
                    System.currentTimeMillis() +
                    '@example.com',
                Username = 'uow.upsert.restricted.' +
                    System.currentTimeMillis() +
                    '@example.com',
                EmailEncodingKey = 'UTF-8',
                LanguageLocaleKey = 'en_US',
                LocaleSidKey = 'en_US',
                TimeZoneSidKey = 'America/Los_Angeles',
                ProfileId = minProfiles[0].Id
            );
            System.runAs(restrictedUser) {
                SObjectUnitOfWork userModeUow = new SObjectUnitOfWork(
                    types,
                    System.AccessLevel.USER_MODE
                );
                userModeUow.registerUpsert(
                    new Account(Name = 'Unauthorized Upsert'),
                    Account.Id
                );
                Boolean upsertBlocked = false;
                try {
                    userModeUow.commitWork();
                } catch (DmlException ex) {
                    upsertBlocked = true;
                }
                System.assert(
                    upsertBlocked,
                    'USER_MODE upsert should be blocked for Minimum Access user.'
                );
            }
        }
    }

    @isTest
    static void testRegisterUpsert_negativeValidations() {
        List<Schema.SObjectType> types = new List<Schema.SObjectType>{
            Account.SObjectType
        };
        SObjectUnitOfWork uow = new SObjectUnitOfWork(types);

        Boolean nullFieldThrew = false;
        try {
            uow.registerUpsert(new Account(Name = 'Test'), null);
        } catch (SObjectUnitOfWork.UnitOfWorkException ex) {
            nullFieldThrew = true;
        }
        System.assert(
            nullFieldThrew,
            'Null externalIdField should throw UnitOfWorkException.'
        );

        Boolean unregisteredTypeThrew = false;
        try {
            uow.registerUpsert(new Contact(LastName = 'Test'), Contact.Id);
        } catch (SObjectUnitOfWork.UnitOfWorkException ex) {
            unregisteredTypeThrew = true;
        }
        System.assert(
            unregisteredTypeThrew,
            'Unregistered SObjectType should throw UnitOfWorkException.'
        );

        Boolean nonExternalIdFieldThrew = false;
        try {
            uow.registerUpsert(new Account(Name = 'Test'), Account.Name);
        } catch (SObjectUnitOfWork.UnitOfWorkException ex) {
            nonExternalIdFieldThrew = true;
        }
        System.assert(
            nonExternalIdFieldThrew,
            'Non-External-ID / non-IdLookup field should throw UnitOfWorkException.'
        );

        Boolean mismatchedFieldThrew = false;
        try {
            uow.registerUpsert(new Account(Name = 'Test'), Contact.Id);
        } catch (SObjectUnitOfWork.UnitOfWorkException ex) {
            mismatchedFieldThrew = true;
        }
        System.assert(
            mismatchedFieldThrew,
            'Field from another SObjectType should throw UnitOfWorkException.'
        );
    }

    @isTest
    static void testRegisterPublish_validationAndNullSafety() {
        SObjectUnitOfWork uow = new SObjectUnitOfWork(
            new List<Schema.SObjectType>{ Account.SObjectType }
        );
        uow.registerPublish((SObject) null);
        uow.registerPublish((List<SObject>) null);

        Boolean nonEventThrew = false;
        try {
            uow.registerPublish(new Account(Name = 'Not An Event'));
        } catch (SObjectUnitOfWork.UnitOfWorkException ex) {
            nonEventThrew = true;
            System.assert(
                ex.getMessage().contains('Platform Event'),
                'Exception message should mention Platform Event.'
            );
        }
        System.assert(
            nonEventThrew,
            'Non-__e SObject passed to registerPublish should throw UnitOfWorkException.'
        );
    }

    @isTest
    static void testRegisterEmail_positiveAndRollbackSafety() {
        List<Schema.SObjectType> types = new List<Schema.SObjectType>{
            Account.SObjectType,
            Contact.SObjectType
        };

        // Positive case: DML succeeds -> email is sent
        SObjectUnitOfWork successUow = new SObjectUnitOfWork(types);
        Account validAcc = TestDataFactory.createAccount(false);
        successUow.registerNew(validAcc);

        Messaging.SingleEmailMessage mail = new Messaging.SingleEmailMessage();
        mail.setToAddresses(new List<String>{ 'test@example.com' });
        mail.setSubject('UoW Success Notification');
        mail.setPlainTextBody('Account created.');
        successUow.registerEmail(mail);
        successUow.registerEmail((Messaging.SingleEmailMessage) null);
        successUow.registerEmail((List<Messaging.SingleEmailMessage>) null);

        Test.startTest();
        successUow.commitWork();
        Integer invocationsAfterSuccess = Limits.getEmailInvocations();

        // Negative case: DML fails -> rollback -> email is NOT sent
        SObjectUnitOfWork failUow = new SObjectUnitOfWork(types);
        Account accForFail = TestDataFactory.createAccount(false);
        failUow.registerNew(accForFail);
        Contact invalidCon = TestDataFactory.createContact(null, false);
        invalidCon.LastName = null;
        failUow.registerNew(invalidCon, Contact.AccountId, accForFail);

        Messaging.SingleEmailMessage failMail = new Messaging.SingleEmailMessage();
        failMail.setToAddresses(new List<String>{ 'fail@example.com' });
        failMail.setSubject('Should Not Send');
        failMail.setPlainTextBody('Should be rolled back.');
        failUow.registerEmail(
            new List<Messaging.SingleEmailMessage>{ failMail }
        );

        Boolean dmlFailed = false;
        try {
            failUow.commitWork();
        } catch (DmlException ex) {
            dmlFailed = true;
        }
        Integer invocationsAfterRollback = Limits.getEmailInvocations();
        Test.stopTest();

        System.assertEquals(
            1,
            invocationsAfterSuccess,
            'Email should be sent once when commitWork succeeds.'
        );
        System.assert(dmlFailed, 'Invalid Contact should cause DmlException.');
        System.assertEquals(
            1,
            invocationsAfterRollback,
            'No additional email invocation should occur when commitWork rolls back.'
        );
    }

    @isTest
    static void testClear_clearsAllQueues() {
        Account existingAcc = TestDataFactory.createAccount(true);
        Account toDeleteAcc = TestDataFactory.createAccount(true);

        SObjectUnitOfWork uow = new SObjectUnitOfWork(
            new List<Schema.SObjectType>{ Account.SObjectType }
        );
        Account newAcc = TestDataFactory.createAccount(false);
        newAcc.Name = 'Cleared New Account';
        uow.registerNew(newAcc);

        existingAcc.Name = 'Cleared Dirty Account';
        uow.registerDirty(existingAcc);

        uow.registerDelete(toDeleteAcc);

        Account upsertAcc = TestDataFactory.createAccount(false);
        upsertAcc.Name = 'Cleared Upsert Account';
        uow.registerUpsert(upsertAcc, Account.Id);

        Messaging.SingleEmailMessage mail = new Messaging.SingleEmailMessage();
        mail.setToAddresses(new List<String>{ 'cleared@example.com' });
        mail.setSubject('Cleared');
        mail.setPlainTextBody('Cleared');
        uow.registerEmail(mail);

        uow.clear();

        Test.startTest();
        uow.commitWork();
        Integer emailInvocations = Limits.getEmailInvocations();
        Test.stopTest();

        System.assertEquals(
            null,
            newAcc.Id,
            'Cleared new record should not be inserted.'
        );
        System.assertEquals(
            null,
            upsertAcc.Id,
            'Cleared upsert record should not be inserted.'
        );
        Account reloadedExisting = [
            SELECT Name
            FROM Account
            WHERE Id = :existingAcc.Id
        ];
        System.assertNotEquals(
            'Cleared Dirty Account',
            reloadedExisting.Name,
            'Cleared dirty record should not be updated.'
        );
        List<Account> remainingToDelete = [
            SELECT Id
            FROM Account
            WHERE Id = :toDeleteAcc.Id
        ];
        System.assertEquals(
            1,
            remainingToDelete.size(),
            'Cleared delete record should not be deleted.'
        );
        System.assertEquals(
            0,
            emailInvocations,
            'Cleared email should not be sent.'
        );
    }
}
