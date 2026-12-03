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
}
