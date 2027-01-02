/**
 * 受控独立 Flyway 迁移入口。
 *
 * <p>由主入口在 SPRING_PROFILES_ACTIVE=migrate 时切换启动：非 Web 进程、不加载 Redis/JWT/业务配置，
 * 仅调用 Flyway.migrate() 执行 classpath:db/migration/V1__baseline.sql；禁止自动 baseline 非空库，
 * 成功退出 0，失败退出非 0。
 */
package com.zukee.itpm.migration;
