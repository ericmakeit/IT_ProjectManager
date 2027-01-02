package com.zukee.itpm.common.security;

import com.zukee.itpm.common.ErrorCode;
import java.nio.charset.StandardCharsets;
import javax.crypto.SecretKey;
import javax.crypto.spec.SecretKeySpec;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;

/**
 * 由环境变量 JWT_SECRET 提供的 HS256 签名密钥，缺失或不足 32 字节时拒绝启动。
 */
@Component
public final class JwtSecret {

    public static final int MIN_BYTES = 32;
    private static final String ALGORITHM = "HmacSHA256";

    private final SecretKey key;

    public JwtSecret(@Value("${jwt.secret:}") String secret) {
        this.key = new SecretKeySpec(requireBytes(secret), ALGORITHM);
    }

    public static byte[] requireBytes(String secret) {
        if (secret == null || secret.isBlank()) {
            throw new IllegalStateException("JWT_SECRET 未配置，须通过环境变量注入至少 32 字节的密钥");
        }
        byte[] bytes = secret.getBytes(StandardCharsets.UTF_8);
        if (bytes.length < MIN_BYTES) {
            throw new IllegalStateException("JWT_SECRET 不足 32 字节（当前 " + bytes.length + " 字节），拒绝启动");
        }
        return bytes;
    }

    public SecretKey key() {
        return key;
    }
}
