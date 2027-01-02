package com.zukee.itpm.config;

import com.zukee.itpm.common.TraceId;
import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import java.io.IOException;
import org.slf4j.MDC;
import org.springframework.web.filter.OncePerRequestFilter;

/**
 * 为每个请求生成或透传 traceId，写入 MDC 与响应头，结束后清理。
 */
public class TraceIdFilter extends OncePerRequestFilter {

    @Override
    protected void doFilterInternal(HttpServletRequest request, HttpServletResponse response,
                                    FilterChain filterChain) throws ServletException, IOException {
        String incoming = request.getHeader(TraceId.HEADER_NAME);
        String traceId = incoming == null || incoming.isBlank() ? TraceId.newId() : incoming;
        MDC.put(TraceId.MDC_KEY, traceId);
        response.setHeader(TraceId.HEADER_NAME, traceId);
        try {
            filterChain.doFilter(request, response);
        } finally {
            MDC.remove(TraceId.MDC_KEY);
        }
    }
}
