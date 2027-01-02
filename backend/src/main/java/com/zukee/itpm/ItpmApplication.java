package com.zukee.itpm;

import com.zukee.itpm.migration.ItpmMigrationApplication;
import com.zukee.itpm.migration.MigrationProfile;
import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.boot.autoconfigure.security.servlet.UserDetailsServiceAutoConfiguration;
import org.springframework.context.annotation.ComponentScan;
import org.springframework.context.annotation.FilterType;

/**
 * 应用唯一主入口；当激活 migrate 配置文件时切换为受控独立迁移进程。
 */
@SpringBootApplication(exclude = UserDetailsServiceAutoConfiguration.class)
@ComponentScan(
        basePackages = "com.zukee.itpm",
        excludeFilters = @ComponentScan.Filter(
                type = FilterType.REGEX,
                pattern = "com\\.zukee\\.itpm\\.migration\\..*"))
public class ItpmApplication {

    public static void main(String[] args) {
        if (MigrationProfile.isActive(args)) {
            ItpmMigrationApplication.run(args);
            return;
        }
        SpringApplication.run(ItpmApplication.class, args);
    }
}
