/**
 * @description       : Test class for SObjectSelector base class validation logic.
 * @author            : PHAT NGUYEN
 * @group             : Selectors
 * @last modified on  : 09-25-2026
 * @last modified by  : PHAT NGUYEN
 **/
@isTest
private class SObjectSelectorTest {
    // ─── Helper stubs ──────────────────────────────────────────────────────

    private class SelectorWithNoIdField extends SObjectSelector {
        public override Schema.SObjectType getSObjectType() {
            return Account.SObjectType;
        }
        public override List<String> getDefaultFields() {
            return new List<String>{ 'Name' };
        }
    }

    private class SelectorWithEmptyFields extends SObjectSelector {
        public override Schema.SObjectType getSObjectType() {
            return Account.SObjectType;
        }
        public override List<String> getDefaultFields() {
            return new List<String>();
        }
    }

    private class SelectorWithNullFields extends SObjectSelector {
        public override Schema.SObjectType getSObjectType() {
            return Account.SObjectType;
        }
        public override List<String> getDefaultFields() {
            return null;
        }
    }

    private class TestAccountSelector extends SObjectSelector {
        public override Schema.SObjectType getSObjectType() {
            return Account.SObjectType;
        }
        public override List<String> getDefaultFields() {
            return new List<String>{ 'Id', 'Name' };
        }
    }

    // ─── Tests ─────────────────────────────────────────────────────────────

    @isTest
    static void testValidation_throwsWhenIdFieldMissing() {
        SObjectSelector.SelectorException caughtEx;

        Test.startTest();
        try {
            new SelectorWithNoIdField().selectAll();
        } catch (SObjectSelector.SelectorException ex) {
            caughtEx = ex;
        }
        Test.stopTest();

        System.assertNotEquals(
            null,
            caughtEx,
            'Should throw SelectorException when Id is missing from default fields.'
        );
        System.assert(
            caughtEx.getMessage().contains('Id field'),
            'Exception message should mention the Id field.'
        );
    }

    @isTest
    static void testValidation_throwsWhenFieldsListIsEmpty() {
        SObjectSelector.SelectorException caughtEx;

        Test.startTest();
        try {
            new SelectorWithEmptyFields().selectAll();
        } catch (SObjectSelector.SelectorException ex) {
            caughtEx = ex;
        }
        Test.stopTest();

        System.assertNotEquals(
            null,
            caughtEx,
            'Should throw SelectorException when default fields list is empty.'
        );
        System.assert(
            caughtEx.getMessage().contains('at least one field'),
            'Exception message should mention at least one field.'
        );
    }

    @isTest
    static void testValidation_throwsWhenFieldsListIsNull() {
        SObjectSelector.SelectorException caughtEx;

        Test.startTest();
        try {
            new SelectorWithNullFields().selectAll();
        } catch (SObjectSelector.SelectorException ex) {
            caughtEx = ex;
        }
        Test.stopTest();

        System.assertNotEquals(
            null,
            caughtEx,
            'Should throw SelectorException when getDefaultFields returns null.'
        );
    }

    @isTest
    static void testSelectById_nullSetReturnsEmpty() {
        Test.startTest();
        Integer queriesBefore = Limits.getQueries();
        List<SObject> result = new TestAccountSelector().selectById(null);
        Integer queriesAfter = Limits.getQueries();
        Test.stopTest();

        System.assertEquals(
            0,
            result.size(),
            'Should return empty list when null Id set is passed.'
        );
        System.assertEquals(
            queriesBefore,
            queriesAfter,
            'Null Id set should not execute any SOQL query.'
        );
    }

    @isTest
    static void testSelectAll_withLimitAndNegativeValidation() {
        TestDataFactory.createAccounts(3, true);

        Test.startTest();
        List<SObject> limited = new TestAccountSelector().selectAll(2);
        Test.stopTest();

        System.assertEquals(
            2,
            limited.size(),
            'selectAll(2) should return at most 2 records.'
        );

        Boolean threwNegative = false;
        try {
            new TestAccountSelector().selectAll(-1);
        } catch (SObjectSelector.SelectorException ex) {
            threwNegative = true;
        }
        System.assert(
            threwNegative,
            'Negative limitCount should throw SelectorException.'
        );
    }

    @isTest
    static void testSelectById_bulk200Plus() {
        List<Account> accounts = TestDataFactory.createAccounts(205, true);
        Set<Id> ids = new Map<Id, Account>(accounts).keySet();

        Test.startTest();
        Integer queriesBefore = Limits.getQueries();
        List<SObject> result = new TestAccountSelector().selectById(ids);
        Integer queriesUsed = Limits.getQueries() - queriesBefore;
        Test.stopTest();

        System.assertEquals(
            205,
            result.size(),
            'Should return all 205 accounts.'
        );
        System.assertEquals(
            1,
            queriesUsed,
            'Bulk selectById should execute in a single SOQL query.'
        );
    }

    @isTest
    static void testWithUserMode_runAsRestrictedUser() {
        TestDataFactory.createAccount(true);

        List<Profile> minProfiles = [
            SELECT Id, Name
            FROM Profile
            WHERE Name = 'Minimum Access - Salesforce'
            LIMIT 1
        ];
        if (minProfiles.isEmpty()) {
            minProfiles = [
                SELECT Id, Name
                FROM Profile
                WHERE Name = 'Standard User'
                LIMIT 1
            ];
        }
        System.assert(
            !minProfiles.isEmpty(),
            'Expected a standard or minimum access profile.'
        );

        User testUser = new User(
            FirstName = 'Selector',
            LastName = 'TestUser',
            Alias = 'selusr',
            Email = 'selector.testuser.' +
                System.currentTimeMillis() +
                '@example.com',
            Username = 'selector.testuser.' +
                System.currentTimeMillis() +
                '@example.com',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'America/Los_Angeles',
            ProfileId = minProfiles[0].Id
        );

        Test.startTest();
        System.runAs(testUser) {
            TestAccountSelector selector = (TestAccountSelector) new TestAccountSelector()
                .withUserMode();
            if (minProfiles[0].Name == 'Minimum Access - Salesforce') {
                Boolean threwQueryEx = false;
                try {
                    selector.selectAll(10);
                } catch (System.QueryException ex) {
                    threwQueryEx = true;
                }
                System.assert(
                    threwQueryEx,
                    'USER_MODE query should fail for Minimum Access user without Account read permission.'
                );
            } else {
                List<Account> results = (List<Account>) selector.selectAll(10);
                System.assertNotEquals(
                    null,
                    results,
                    'USER_MODE query should return a non-null list.'
                );
            }
        }
        Test.stopTest();
    }

    @isTest
    static void testSelectMapById_nullAndEmptyGuard() {
        Test.startTest();
        Integer queriesBefore = Limits.getQueries();
        Map<Id, SObject> nullResult = new TestAccountSelector()
            .selectMapById(null);
        Map<Id, SObject> emptyResult = new TestAccountSelector()
            .selectMapById(new Set<Id>());
        Integer queriesAfter = Limits.getQueries();
        Test.stopTest();

        System.assertEquals(
            0,
            nullResult.size(),
            'Null Set<Id> should return empty map.'
        );
        System.assertEquals(
            0,
            emptyResult.size(),
            'Empty Set<Id> should return empty map.'
        );
        System.assertEquals(
            queriesBefore,
            queriesAfter,
            'Null/empty Set<Id> should execute 0 SOQL queries.'
        );
    }

    @isTest
    static void testSelectMapById_returnsKeyedMapAndRespectsUserMode() {
        List<Account> accounts = TestDataFactory.createAccounts(3, true);
        Set<Id> ids = new Map<Id, Account>(accounts).keySet();

        Test.startTest();
        Map<Id, SObject> resultMap = new TestAccountSelector()
            .withUserMode()
            .selectMapById(ids);
        Test.stopTest();

        System.assertEquals(
            3,
            resultMap.size(),
            'selectMapById should return all 3 accounts keyed by Id.'
        );
        for (Account acc : accounts) {
            System.assert(
                resultMap.containsKey(acc.Id),
                'Map should contain key ' + acc.Id
            );
            System.assertEquals(
                acc.Name,
                ((Account) resultMap.get(acc.Id)).Name,
                'Mapped record Name should match.'
            );
        }
    }
}
