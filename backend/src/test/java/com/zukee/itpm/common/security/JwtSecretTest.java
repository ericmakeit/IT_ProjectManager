package com.zukee.itpm.common.security;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import com.nimbusds.jose.JWSAlgorithm;
import com.nimbusds.jose.JWSHeader;
import com.nimbusds.jose.crypto.MACSigner;
import com.nimbusds.jwt.JWTClaimsSet;
import com.nimbusds.jwt.SignedJWT;
import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.util.Date;
import org.junit.jupiter.api.Test;
import org.springframework.security.oauth2.jose.jws.MacAlgorithm;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.security.oauth2.jwt.NimbusJwtDecoder;

class JwtSecretTest {

    private static final String VALID_SECRET = "test-only-secret-for-unit-verification-32b";

    @Test
    void rejectsMissingOrShortSecret() {
        assertThatThrownBy(() -> JwtSecret.requireBytes(null))
                .isInstanceOf(IllegalStateException.class)
                .hasMessageContaining("JWT_SECRET");
        assertThatThrownBy(() -> JwtSecret.requireBytes(""))
                .isInstanceOf(IllegalStateException.class);
        assertThatThrownBy(() -> JwtSecret.requireBytes("short".repeat(4)))
                .isInstanceOf(IllegalStateException.class)
                .hasMessageContaining("32");
    }

    @Test
    void acceptsAtLeast32Bytes() {
        assertThat(JwtSecret.requireBytes("a".repeat(32))).hasSize(32);
        String multibyte = "密".repeat(11); // 33 UTF-8 bytes
        assertThat(multibyte.getBytes(StandardCharsets.UTF_8)).hasSize(33);
        assertThat(JwtSecret.requireBytes(multibyte)).hasSize(33);
        assertThat(new JwtSecret(VALID_SECRET).key().getEncoded()).hasSizeGreaterThanOrEqualTo(32);
    }

    @Test
    void hs256DecoderAcceptsSignedTokenAndRejectsWrongSigner() throws Exception {
        JwtSecret secret = new JwtSecret(VALID_SECRET);
        JwtDecoder decoder = NimbusJwtDecoder.withSecretKey(secret.key())
                .macAlgorithm(MacAlgorithm.HS256)
                .build();

        SignedJWT valid = sign(VALID_SECRET, Instant.now().plusSeconds(600));
        assertThat(decoder.decode(valid.serialize()).getSubject()).isEqualTo("tester");

        SignedJWT wrongKey = sign("another-test-secret-for-unit-verification-32b", Instant.now().plusSeconds(600));
        assertThatThrownBy(() -> decoder.decode(wrongKey.serialize()))
                .isInstanceOf(JwtException.class);

        SignedJWT expired = sign(VALID_SECRET, Instant.now().minusSeconds(60));
        assertThatThrownBy(() -> decoder.decode(expired.serialize()))
                .isInstanceOf(JwtException.class);
    }

    private static SignedJWT sign(String secret, Instant expiresAt) throws Exception {
        SignedJWT jwt = new SignedJWT(
                new JWSHeader.Builder(JWSAlgorithm.HS256).build(),
                new JWTClaimsSet.Builder()
                        .subject("tester")
                        .expirationTime(Date.from(expiresAt))
                        .build());
        jwt.sign(new MACSigner(secret));
        return jwt;
    }
}
