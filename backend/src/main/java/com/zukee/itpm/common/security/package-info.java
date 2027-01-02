/**
 * 无状态 JWT 资源服务器支撑：JWT_SECRET 强度校验与安全失败响应。
 *
 * <p>阶段 0 不实现登录与用户认证（属阶段 1），仅校验环境变量注入的签名密钥并统一 401 / 403 返回体。
 */
package com.zukee.itpm.common.security;
