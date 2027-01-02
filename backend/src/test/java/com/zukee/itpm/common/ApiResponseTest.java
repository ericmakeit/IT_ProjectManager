package com.zukee.itpm.common;

import static org.assertj.core.api.Assertions.assertThat;

import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;
import org.slf4j.MDC;

class ApiResponseTest {

    @AfterEach
    void clearMdc() {
        MDC.clear();
    }

    @Test
    void successUsesZeroCodeAndCurrentTraceId() {
        MDC.put(TraceId.MDC_KEY, "abc123def456");

        ApiResponse<String> response = ApiResponse.ok("payload");

        assertThat(response.code()).isZero();
        assertThat(response.message()).isEqualTo("OK");
        assertThat(response.data()).isEqualTo("payload");
        assertThat(response.traceId()).isEqualTo("abc123def456");
    }

    @Test
    void errorCarriesErrorCodeAndMessage() {
        MDC.put(TraceId.MDC_KEY, "trace0000001");

        ApiResponse<Void> response = ApiResponse.error(ErrorCode.FORBIDDEN, "无成本查看权限");

        assertThat(response.code()).isEqualTo(10003);
        assertThat(response.message()).isEqualTo("无成本查看权限");
        assertThat(response.data()).isNull();
        assertThat(response.traceId()).isEqualTo("trace0000001");
    }

    @Test
    void bizExceptionRetainsErrorCode() {
        BizException ex = new BizException(ErrorCode.INVALID_ARGUMENT, "金额须为定点小数");

        assertThat(ex.errorCode()).isEqualTo(ErrorCode.INVALID_ARGUMENT);
        assertThat(ex.getMessage()).isEqualTo("金额须为定点小数");
        assertThat(ApiResponse.error(ex.errorCode(), ex.getMessage()).code()).isEqualTo(10002);
    }

    @Test
    void traceIdGeneratedWhenMdcEmpty() {
        assertThat(TraceId.current()).hasSize(12).matches("[0-9a-f]{12}");
    }
}
