package com.zukee.itpm.config;

import static org.assertj.core.api.Assertions.assertThat;

import java.util.Properties;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.config.YamlPropertiesFactoryBean;
import org.springframework.core.io.ClassPathResource;

class ApplicationConfigTest {

    @Test
    void baselineSecurityAndMigrationSettingsAreSafeByDefault() {
        Properties app = load("application.yml");

        assertThat(app.getProperty("server.port")).isEqualTo("${SERVER_PORT:8080}");
        assertThat(app.getProperty("spring.flyway.enabled")).isEqualTo("false");
        assertThat(app.getProperty("spring.flyway.baseline-on-migrate")).isEqualTo("false");
        assertThat(app.getProperty("spring.flyway.locations")).isEqualTo("classpath:db/migration");
        assertThat(app.getProperty("springdoc.api-docs.enabled")).isEqualTo("false");
        assertThat(app.getProperty("springdoc.swagger-ui.enabled")).isEqualTo("false");
        assertThat(app.getProperty("management.endpoints.web.exposure.include")).isEqualTo("health");
        assertThat(app.getProperty("management.endpoint.health.show-details")).isEqualTo("never");
        assertThat(app.getProperty("mybatis-plus.global-config.db-config.logic-delete-field"))
                .isEqualTo("isDeleted");
        assertThat(app.getProperty("mybatis-plus.global-config.db-config.logic-delete-value"))
                .isEqualTo("true");
        assertThat(app.getProperty("mybatis-plus.global-config.db-config.logic-not-delete-value"))
                .isEqualTo("false");
        assertThat(app.getProperty("jwt.secret")).isEqualTo("${JWT_SECRET:}");
    }

    @Test
    void migrateProfileIsNonWeb() {
        Properties migrate = load("application-migrate.yml");

        assertThat(migrate.getProperty("spring.main.web-application-type")).isEqualTo("none");
        assertThat(migrate.getProperty("spring.flyway.enabled")).isEqualTo("false");
    }

    private static Properties load(String resource) {
        YamlPropertiesFactoryBean factory = new YamlPropertiesFactoryBean();
        factory.setResources(new ClassPathResource(resource));
        return factory.getObject();
    }
}
