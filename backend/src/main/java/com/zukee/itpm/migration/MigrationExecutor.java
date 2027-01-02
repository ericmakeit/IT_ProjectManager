package com.zukee.itpm.migration;

import org.flywaydb.core.Flyway;
import org.flywaydb.core.api.output.MigrateResult;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Component;

/**
 * 执行一次 Flyway migrate()，将结果映射为进程退出码（0 成功，1 失败）。
 */
@Component
public class MigrationExecutor {

    private static final Logger log = LoggerFactory.getLogger(MigrationExecutor.class);
    public static final int EXIT_SUCCESS = 0;
    public static final int EXIT_FAILURE = 1;

    private final Flyway flyway;

    public MigrationExecutor(Flyway flyway) {
        this.flyway = flyway;
    }

    public int migrate() {
        try {
            MigrateResult result = flyway.migrate();
            log.info("Flyway 迁移成功，本次执行脚本数：{}", result.migrationsExecuted);
            return EXIT_SUCCESS;
        } catch (Exception ex) {
            log.error("Flyway 迁移失败", ex);
            return EXIT_FAILURE;
        }
    }
}
