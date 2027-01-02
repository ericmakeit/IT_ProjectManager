package com.zukee.itpm.migration;

import com.baomidou.mybatisplus.autoconfigure.MybatisPlusAutoConfiguration;
import javax.sql.DataSource;
import org.flywaydb.core.Flyway;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.boot.SpringApplication;
import org.springframework.boot.WebApplicationType;
import org.springframework.boot.actuate.autoconfigure.endpoint.web.WebEndpointAutoConfiguration;
import org.springframework.boot.actuate.autoconfigure.health.HealthContributorAutoConfiguration;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.boot.autoconfigure.data.redis.RedisAutoConfiguration;
import org.springframework.boot.autoconfigure.quartz.QuartzAutoConfiguration;
import org.springframework.boot.autoconfigure.security.oauth2.resource.servlet.OAuth2ResourceServerAutoConfiguration;
import org.springframework.boot.autoconfigure.security.servlet.SecurityAutoConfiguration;
import org.springframework.boot.autoconfigure.security.servlet.UserDetailsServiceAutoConfiguration;
import org.springframework.boot.builder.SpringApplicationBuilder;
import org.springframework.context.ConfigurableApplicationContext;
import org.springframework.context.annotation.Bean;

/**
 * 独立迁移进程：仅保留 DataSource 与显式 Flyway 配置，不启动 Web、Redis、Quartz、JWT 与业务配置。
 *
 * <p>严禁自动 baseline 非空库；迁移成功以 0 退出，失败以非 0 退出。
 */
@SpringBootApplication(
        scanBasePackages = "com.zukee.itpm.migration",
        exclude = {
            RedisAutoConfiguration.class,
            QuartzAutoConfiguration.class,
            SecurityAutoConfiguration.class,
            UserDetailsServiceAutoConfiguration.class,
            OAuth2ResourceServerAutoConfiguration.class,
            MybatisPlusAutoConfiguration.class,
            WebEndpointAutoConfiguration.class,
            HealthContributorAutoConfiguration.class
        })
public class ItpmMigrationApplication {

    public static final String MIGRATION_LOCATION = "classpath:db/migration";

    private static final Logger log = LoggerFactory.getLogger(ItpmMigrationApplication.class);

    @Bean
    public Flyway flyway(DataSource dataSource) {
        return createFlyway(dataSource);
    }

    static Flyway createFlyway(DataSource dataSource) {
        return Flyway.configure()
                .dataSource(dataSource)
                .locations(MIGRATION_LOCATION)
                .baselineOnMigrate(false)
                .validateOnMigrate(true)
                .load();
    }

    public static void run(String[] args) {
        ConfigurableApplicationContext context = null;
        try {
            context = new SpringApplicationBuilder(ItpmMigrationApplication.class)
                    .web(WebApplicationType.NONE)
                    .profiles(MigrationProfile.PROFILE)
                    .run(args);
            int code = context.getBean(MigrationExecutor.class).migrate();
            System.exit(SpringApplication.exit(context, () -> code));
        } catch (Exception ex) {
            log.error("独立迁移入口启动失败", ex);
            if (context != null) {
                System.exit(SpringApplication.exit(context, () -> MigrationExecutor.EXIT_FAILURE));
            }
            System.exit(MigrationExecutor.EXIT_FAILURE);
        }
    }
}
