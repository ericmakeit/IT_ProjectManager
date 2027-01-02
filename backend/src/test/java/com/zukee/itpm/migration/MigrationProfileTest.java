package com.zukee.itpm.migration;

import static org.assertj.core.api.Assertions.assertThat;
import static org.junit.jupiter.api.Assumptions.assumeFalse;

import org.junit.jupiter.api.Test;

class MigrationProfileTest {

    @Test
    void detectsMigrateInCommaSeparatedProfiles() {
        assertThat(MigrationProfile.containsMigrate("migrate")).isTrue();
        assertThat(MigrationProfile.containsMigrate("prod, migrate")).isTrue();
        assertThat(MigrationProfile.containsMigrate(" migrate ")).isTrue();
        assertThat(MigrationProfile.containsMigrate("prod")).isFalse();
        assertThat(MigrationProfile.containsMigrate("")).isFalse();
        assertThat(MigrationProfile.containsMigrate(null)).isFalse();
    }

    @Test
    void detectsMigrateFromCommandLineArgument() {
        String previous = System.getProperty("spring.profiles.active");
        System.clearProperty("spring.profiles.active");
        try {
            assumeFalse(MigrationProfile.containsMigrate(System.getenv("SPRING_PROFILES_ACTIVE")));

            assertThat(MigrationProfile.isActive(new String[] {"--spring.profiles.active=prod,migrate"}))
                    .isTrue();
            assertThat(MigrationProfile.isActive(new String[] {"--spring.profiles.active=prod", "--server.port=8080"}))
                    .isFalse();
        } finally {
            if (previous != null) {
                System.setProperty("spring.profiles.active", previous);
            }
        }
    }
}
