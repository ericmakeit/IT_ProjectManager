package com.zukee.itpm;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.header;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.nimbusds.jose.JWSAlgorithm;
import com.nimbusds.jose.JWSHeader;
import com.nimbusds.jose.crypto.MACSigner;
import com.nimbusds.jwt.JWTClaimsSet;
import com.nimbusds.jwt.SignedJWT;
import java.time.Instant;
import java.util.Date;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.ApplicationContext;
import org.springframework.security.core.userdetails.UserDetailsService;
import org.springframework.test.web.servlet.MockMvc;

/**
 * 不依赖 DB / Redis / 外部服务的 Web 安全基线接口测试。
 */
@SpringBootTest(properties = {
        "jwt.secret=test-only-secret-for-unit-verification-32b",
        "spring.autoconfigure.exclude="
                + "org.springframework.boot.autoconfigure.jdbc.DataSourceAutoConfiguration,"
                + "org.springframework.boot.autoconfigure.data.redis.RedisAutoConfiguration,"
                + "org.springframework.boot.autoconfigure.quartz.QuartzAutoConfiguration,"
                + "com.baomidou.mybatisplus.autoconfigure.MybatisPlusAutoConfiguration"
})
@AutoConfigureMockMvc
class SecurityIntegrationTest {

    private static final String TEST_SECRET = "test-only-secret-for-unit-verification-32b";

    @Autowired
    private MockMvc mockMvc;

    @Autowired
    private ApplicationContext applicationContext;

    @Test
    void healthIsAnonymousAndDoesNotExposeDetails() throws Exception {
        mockMvc.perform(get("/actuator/health"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.status").value("UP"))
                .andExpect(jsonPath("$.details").doesNotExist())
                .andExpect(header().exists("X-Trace-Id"));
    }

    @Test
    void nonHealthEndpointsRequireJwt() throws Exception {
        mockMvc.perform(get("/api/v1/anything"))
                .andExpect(status().isUnauthorized())
                .andExpect(jsonPath("$.code").value(10001))
                .andExpect(jsonPath("$.traceId").isNotEmpty());
    }

    @Test
    void invalidJwtIsRejected() throws Exception {
        mockMvc.perform(get("/api/v1/anything")
                        .header("Authorization", "Bearer invalid.jwt.token"))
                .andExpect(status().isUnauthorized())
                .andExpect(jsonPath("$.code").value(10001));
    }

    @Test
    void validJwtPassesAuthentication() throws Exception {
        mockMvc.perform(get("/api/v1/anything")
                        .header("Authorization", "Bearer " + signedToken()))
                .andExpect(status().isNotFound())
                .andExpect(jsonPath("$.code").value(10004));
    }

    @Test
    void healthOnlyAllowsGetAndOtherActuatorEndpointsAreNotExposed() throws Exception {
        mockMvc.perform(post("/actuator/health"))
                .andExpect(status().isUnauthorized());
        mockMvc.perform(get("/actuator/env"))
                .andExpect(status().isUnauthorized());
        mockMvc.perform(get("/actuator/env")
                        .header("Authorization", "Bearer " + signedToken()))
                .andExpect(status().isNotFound());
    }

    @Test
    void noDefaultUserAccountExists() {
        assertThat(applicationContext.getBeansOfType(UserDetailsService.class)).isEmpty();
        assertThat(applicationContext.containsBean("migrationExecutor")).isFalse();
        assertThat(applicationContext.containsBean("itpmMigrationApplication")).isFalse();
    }

    private static String signedToken() throws Exception {
        SignedJWT jwt = new SignedJWT(
                new JWSHeader.Builder(JWSAlgorithm.HS256).build(),
                new JWTClaimsSet.Builder()
                        .subject("1001")
                        .expirationTime(Date.from(Instant.now().plusSeconds(600)))
                        .build());
        jwt.sign(new MACSigner(TEST_SECRET));
        return jwt.serialize();
    }
}
