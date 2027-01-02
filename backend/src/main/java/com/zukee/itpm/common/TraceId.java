package com.zukee.itpm.common;

import java.util.UUID;
import org.slf4j.MDC;

/**
 * 请求链路标识，写入 MDC 并随统一返回体与响应头输出。
 */
public final class TraceId {

    public static final String MDC_KEY = "traceId";
    public static final String HEADER_NAME = "X-Trace-Id";

    private TraceId() {}

    public static String newId() {
        return UUID.randomUUID().toString().replace("-", "").substring(0, 12);
    }

    public static String current() {
        String existing = MDC.get(MDC_KEY);
        return existing == null || existing.isBlank() ? newId() : existing;
    }
}
