package com.zukee.itpm.config;

import org.mybatis.spring.annotation.MapperScan;
import org.springframework.context.annotation.Configuration;

/**
 * MyBatis-Plus Mapper 扫描配置；逻辑删除由 application.yml 全局配置统一注入，业务代码不手写 is_deleted。
 */
@Configuration
@MapperScan("com.zukee.itpm.**.mapper")
public class MybatisPlusConfig {}
