package com.zukee.itpm.common;

import org.springframework.http.HttpStatus;

/**
 * 统一错误码，分段遵循《IT项目管理系统开发说明文档》第八章（二）。
 */
public enum ErrorCode {
    OK(0, "OK", HttpStatus.OK),
    UNAUTHORIZED(10001, "未登录或令牌无效", HttpStatus.UNAUTHORIZED),
    INVALID_ARGUMENT(10002, "参数校验失败", HttpStatus.BAD_REQUEST),
    FORBIDDEN(10003, "无权限访问", HttpStatus.FORBIDDEN),
    NOT_FOUND(10004, "资源不存在", HttpStatus.NOT_FOUND),
    METHOD_NOT_ALLOWED(10005, "请求方法不支持", HttpStatus.METHOD_NOT_ALLOWED),
    INTERNAL_ERROR(10999, "系统内部错误", HttpStatus.INTERNAL_SERVER_ERROR);

    private final int code;
    private final String defaultMessage;
    private final HttpStatus status;

    ErrorCode(int code, String defaultMessage, HttpStatus status) {
        this.code = code;
        this.defaultMessage = defaultMessage;
        this.status = status;
    }

    public int code() {
        return code;
    }

    public String defaultMessage() {
        return defaultMessage;
    }

    public HttpStatus status() {
        return status;
    }
}
