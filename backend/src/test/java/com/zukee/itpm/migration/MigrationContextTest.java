package com.zukee.itpm.migration;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.mock;

import com.zukee.itpm.common.security.JwtSecret;
import javax.sql.DataSource;
import org.flywaydb.core.Flyway;
import org.junit.jupiter.api.Test;
import org.springframework.boot.WebApplicationType;
import org.springframework.boot.autoconfigure.data.redis.RedisConnectionDetails;
import org.springframework.boot.builder.SpringApplicationBuilder;
import org.springframework.boot.web.context.WebServerApplicationContext;
import org.springframework.context.ConfigurableApplicationContext;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.data.redis.connection.RedisConnectionFactory;
import org.springframework.scheduling.quartz.SchedulerFactoryBean;

/**
 * 验证独立迁移上下文不启动 Web、JWT、Redis、Quartz，且无需外部服务即可完成装配。
 */
class MigrationContextTest {

    @Test
    void migrateProfileBootsWithoutWebJwtRedisOrQuartz() {
        try (ConfigurableApplicationContext context = new SpringApplicationBuilder(
                        ItpmMigrationApplication.class, MockDataSourceConfig.class)
                .web(WebApplicationType.NONE)
                .profiles(MigrationProfile.PROFILE)
                .run()) {
            assertThat(context.getEnvironment().getActiveProfiles()).containsExactly("migrate");
            assertThat(context.getBean(MigrationExecutor.class)).isNotNull();
            assertThat(context.getBean(Flyway.class).getConfiguration().isBaselineOnMigrate()).isFalse();
            assertThat(context.getBeansOfType(JwtSecret.class)).isEmpty();
            assertThat(context.getBeansOfType(RedisConnectionFactory.class)).isEmpty();
            assertThat(context.getBeansOfType(RedisConnectionDetails.class)).isEmpty();
            assertThat(context.getBeansOfType(SchedulerFactoryBean.class)).isEmpty();
            assertThat(context.getBeansOfType(WebServerApplicationContext.class)).isEmpty();
        }
    }

    @Configuration(proxyBeanMethods = false)
    static class MockDataSourceConfig {

        @Bean
        DataSource dataSource() {
            return mock(DataSource.class);
        }
    }
}
