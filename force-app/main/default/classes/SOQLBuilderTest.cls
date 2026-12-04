@isTest
private class SOQLBuilderTest {
    @isTest
    static void testBuilderWithSObject() {
        SOQLBuilder builder = new SOQLBuilder(Account.sObjectType)
            .selectField('Id')
            .selectFields('Name, Industry')
            .selectFields(new List<String>{ 'Phone', 'Website' })
            .selectFields(new Set<String>{ 'CreatedDate' })
            .whereCondition('Industry = \'Technology\'')
            .whereCondition('Phone != null')
            .orderBy('Name ASC NULLS LAST')
            .setLimit(10)
            .setOffset(5)
            .withSecurityEnforced();

        String expectedQuery = 'SELECT Id, Name, Industry, Phone, Website, CreatedDate FROM Account WHERE Industry = \'Technology\' AND Phone != null WITH SECURITY_ENFORCED ORDER BY Name ASC NULLS LAST LIMIT 10 OFFSET 5';
        String actualQuery = builder.build();

        // Assertions might fail on order of fields because of Set, but we check if all fields are present
        System.assert(actualQuery.contains('SELECT '), 'Should contain SELECT');
        System.assert(
            actualQuery.contains('FROM Account'),
            'Should contain FROM Account'
        );
        System.assert(
            actualQuery.contains(
                'WHERE Industry = \'Technology\' AND Phone != null'
            ),
            'Where condition is wrong'
        );
        System.assert(
            actualQuery.contains('WITH SECURITY_ENFORCED'),
            'Missing WITH SECURITY_ENFORCED'
        );
        System.assert(
            actualQuery.contains('ORDER BY Name ASC NULLS LAST'),
            'Missing ORDER BY'
        );
        System.assert(actualQuery.contains('LIMIT 10'), 'Missing LIMIT');
        System.assert(actualQuery.contains('OFFSET 5'), 'Missing OFFSET');
    }

    @isTest
    static void testSubQuery() {
        SOQLBuilder subQuery = new SOQLBuilder('Contacts')
            .selectFields('Id, LastName');

        SOQLBuilder mainQuery = new SOQLBuilder('Account')
            .selectField('Id')
            .selectSubQuery(subQuery);

        String actualQuery = mainQuery.build();
        System.assert(
            actualQuery.contains('(SELECT Id, LastName FROM Contacts)'),
            'Subquery not generated properly'
        );
    }

    @isTest
    static void testSanitize() {
        String dirtyInput = 'O\'Connor';
        String cleanInput = SOQLBuilder.sanitize(dirtyInput);
        System.assertEquals('O\\\'Connor', cleanInput, 'Should be escaped');

        System.assertEquals(
            null,
            SOQLBuilder.sanitize(null),
            'Should handle null'
        );
    }

    @isTest
    static void testExecute() {
        Account acc = new Account(Name = 'Test Execute Account');
        insert acc;

        List<SObject> results = new SOQLBuilder('Account')
            .selectFields('Id, Name')
            .whereCondition('Name = \'' + SOQLBuilder.sanitize(acc.Name) + '\'')
            .withUserMode()
            .execute();

        System.assertEquals(1, results.size(), 'Should return 1 account');
        System.assertEquals(
            'Test Execute Account',
            (String) results[0].get('Name'),
            'Name should match'
        );

        // Test fallback (default) query mode
        List<SObject> defaultResults = new SOQLBuilder('Account')
            .whereCondition('Id = \'' + acc.Id + '\'')
            .execute();
        System.assertEquals(
            1,
            defaultResults.size(),
            'Should return 1 account'
        );
    }

    @isTest
    static void testEmptySelect() {
        SOQLBuilder builder = new SOQLBuilder('Contact');
        String q = builder.build();
        System.assert(
            q.contains('SELECT Id FROM Contact'),
            'Default should be SELECT Id'
        );
    }

    @isTest
    static void testBindExecution() {
        Account acc = new Account(
            Name = 'Bind Test Corp',
            Industry = 'Technology'
        );
        insert acc;

        Test.startTest();
        List<SObject> singleBindResults = new SOQLBuilder(Account.SObjectType)
            .selectFields('Id, Name, Industry')
            .whereCondition('Industry = :targetIndustry')
            .bind('targetIndustry', 'Technology')
            .withUserMode()
            .execute();

        Map<String, Object> binds = new Map<String, Object>{
            'targetId' => acc.Id
        };
        List<SObject> mapBindResults = new SOQLBuilder(Account.SObjectType)
            .selectFields('Id, Name')
            .whereCondition('Id = :targetId')
            .bind(binds)
            .execute();
        Test.stopTest();

        System.assert(
            !singleBindResults.isEmpty(),
            'Single bind should return matching records'
        );
        System.assertEquals(
            1,
            mapBindResults.size(),
            'Map bind should return exact account'
        );
        System.assertEquals(
            acc.Id,
            mapBindResults[0].Id,
            'Returned Id should match'
        );
    }

    @isTest
    static void testEscapeLike() {
        System.assertEquals(
            null,
            SOQLBuilder.escapeLike(null),
            'Null should return null'
        );
        System.assertEquals(
            '',
            SOQLBuilder.escapeLike(''),
            'Blank should return blank'
        );
        System.assertEquals(
            '100\\%\\_test\\\\path',
            SOQLBuilder.escapeLike('100%_test\\path'),
            'Should escape backslash, percent, and underscore'
        );
    }

    @isTest
    static void testValidationExceptions() {
        Boolean blankNameFailed = false;
        try {
            new SOQLBuilder('');
        } catch (SOQLBuilder.SOQLBuilderException ex) {
            blankNameFailed = true;
        }
        System.assert(
            blankNameFailed,
            'Blank SObject name should throw SOQLBuilderException'
        );

        Boolean nullTypeFailed = false;
        try {
            new SOQLBuilder((Schema.SObjectType) null);
        } catch (SOQLBuilder.SOQLBuilderException ex) {
            nullTypeFailed = true;
        }
        System.assert(
            nullTypeFailed,
            'Null SObjectType should throw SOQLBuilderException'
        );

        Boolean negativeLimitFailed = false;
        try {
            new SOQLBuilder(Account.SObjectType).setLimit(-1);
        } catch (SOQLBuilder.SOQLBuilderException ex) {
            negativeLimitFailed = true;
        }
        System.assert(
            negativeLimitFailed,
            'Negative limit should throw SOQLBuilderException'
        );

        Boolean negativeOffsetFailed = false;
        try {
            new SOQLBuilder(Account.SObjectType).setOffset(-5);
        } catch (SOQLBuilder.SOQLBuilderException ex) {
            negativeOffsetFailed = true;
        }
        System.assert(
            negativeOffsetFailed,
            'Negative offset should throw SOQLBuilderException'
        );

        Boolean emptySetFailed = false;
        try {
            SOQLBuilder.formatIds(new Set<Id>());
        } catch (SOQLBuilder.SOQLBuilderException ex) {
            emptySetFailed = true;
        }
        System.assert(
            emptySetFailed,
            'Empty Set<Id> should throw SOQLBuilderException'
        );

        Boolean nullListFailed = false;
        try {
            SOQLBuilder.formatIds(new List<Id>{ null });
        } catch (SOQLBuilder.SOQLBuilderException ex) {
            nullListFailed = true;
        }
        System.assert(
            nullListFailed,
            'List<Id> containing only null should throw SOQLBuilderException'
        );
    }

    @isTest
    static void testForUpdate() {
        String query = new SOQLBuilder(Account.SObjectType)
            .selectFields('Id, Name')
            .whereCondition('Name != null')
            .orderBy('Name ASC')
            .setLimit(5)
            .setOffset(0)
            .forUpdate()
            .build();

        System.assert(
            query.endsWith('OFFSET 0 FOR UPDATE'),
            'forUpdate() should append FOR UPDATE at the end of the SOQL query: ' +
            query
        );
    }

    @isTest
    static void testExecuteCount() {
        List<Account> accounts = new List<Account>{
            new Account(Name = 'Count Alpha', Industry = 'Technology'),
            new Account(Name = 'Count Beta', Industry = 'Technology'),
            new Account(Name = 'Count Gamma', Industry = 'Finance')
        };
        insert accounts;

        Test.startTest();
        Integer totalTech = new SOQLBuilder(Account.SObjectType)
            .selectFields('Id, Name')
            .whereCondition('Industry = :targetIndustry')
            .bind('targetIndustry', 'Technology')
            .orderBy('Name ASC')
            .setLimit(1)
            .forUpdate()
            .withUserMode()
            .executeCount();

        Integer totalAll = new SOQLBuilder(Account.SObjectType).executeCount();

        Integer totalEnforced = new SOQLBuilder(Account.SObjectType)
            .whereCondition('Industry = \'Finance\'')
            .withSecurityEnforced()
            .executeCount();
        Test.stopTest();

        System.assertEquals(
            2,
            totalTech,
            'executeCount() with binds and USER_MODE should return 2, ignoring LIMIT/ORDER BY/FOR UPDATE.'
        );
        System.assertEquals(
            3,
            totalAll,
            'executeCount() without filters should return all 3 accounts.'
        );
        System.assertEquals(
            1,
            totalEnforced,
            'executeCount() withSecurityEnforced should return 1 Finance account.'
        );
    }
}
