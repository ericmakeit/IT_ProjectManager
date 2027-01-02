package com.zukee.itpm.migration;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

import javax.sql.DataSource;
import org.flywaydb.core.Flyway;
import org.flywaydb.core.api.Location;
import org.flywaydb.core.api.output.MigrateResult;
import org.junit.jupiter.api.Test;

class MigrationExecutorTest {

    @Test
    void returnsZeroWhenMigrateSucceeds() {
        Flyway flyway = mock(Flyway.class);
        MigrateResult result = new MigrateResult("public", "1", "1");
        result.migrationsExecuted = 1;
        when(flyway.migrate()).thenReturn(result);

        assertThat(new MigrationExecutor(flyway).migrate()).isEqualTo(MigrationExecutor.EXIT_SUCCESS);
    }

    @Test
    void returnsNonZeroWhenMigrateFails() {
        Flyway flyway = mock(Flyway.class);
        when(flyway.migrate()).thenThrow(new IllegalStateException("migration failed"));

        assertThat(new MigrationExecutor(flyway).migrate()).isEqualTo(MigrationExecutor.EXIT_FAILURE);
    }

    @Test
    void flywayConfigurationTargetsBaselineWithoutAutoBaseline() {
        DataSource dataSource = mock(DataSource.class);

        Flyway flyway = ItpmMigrationApplication.createFlyway(dataSource);

        assertThat(flyway.getConfiguration().getDataSource()).isSameAs(dataSource);
        assertThat(flyway.getConfiguration().isBaselineOnMigrate()).isFalse();
        assertThat(flyway.getConfiguration().isValidateOnMigrate()).isTrue();
        assertThat(flyway.getConfiguration().getLocations())
                .extracting(Location::getDescriptor)
                .containsExactly("classpath:db/migration");
    }
}
