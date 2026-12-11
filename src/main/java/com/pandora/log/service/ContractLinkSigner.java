package com.pandora.log.service;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.time.Instant;
import java.util.Base64;
import java.util.Set;

import javax.crypto.Mac;
import javax.crypto.spec.SecretKeySpec;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;
import org.springframework.web.servlet.support.ServletUriComponentsBuilder;

import com.pandora.log.common.BusinessException;
import com.pandora.log.common.CurrentUser;
import com.pandora.log.common.ErrorCode;
import com.pandora.log.entity.User;
import com.pandora.log.mapper.PermissionMapper;
import com.pandora.log.mapper.UserMapper;

@Service
public class ContractLinkSigner {
    private static final long TTL_SECONDS = 120;
    private final byte[] key;
    private final UserMapper users;
    private final PermissionMapper permissions;

    public ContractLinkSigner(@Value("${app.jwt.secret}") String jwtSecret,
            UserMapper users, PermissionMapper permissions) {
        this.key = ("contract-download-v1:" + jwtSecret).getBytes(StandardCharsets.UTF_8);
        this.users = users;
        this.permissions = permissions;
    }

    public String url(Long employeeId, Long fileId, Long requesterId) {
        User requester = users.findById(requesterId);
        if (requester == null || requester.isDisabled()) throw new BusinessException(ErrorCode.FORBIDDEN);
        long expires = Instant.now().getEpochSecond() + TTL_SECONDS;
        int version = requester.getAuthVersion();
        String signature = sign(employeeId, fileId, requesterId, version, expires);
        return ServletUriComponentsBuilder.fromCurrentContextPath()
                .path("/api/hr/contract-links/{employeeId}/{fileId}")
                .queryParam("u", requesterId).queryParam("v", version)
                .queryParam("e", expires).queryParam("sig", signature)
                .buildAndExpand(employeeId, fileId).toUriString();
    }

    public CurrentUser verify(Long employeeId, Long fileId, Long requesterId,
            Integer version, Long expires, String signature) {
        long now = Instant.now().getEpochSecond();
        if (employeeId == null || fileId == null || requesterId == null || version == null ||
                expires == null || signature == null || expires < now || expires > now + TTL_SECONDS ||
                !MessageDigest.isEqual(signature.getBytes(StandardCharsets.US_ASCII),
                        sign(employeeId, fileId, requesterId, version, expires).getBytes(StandardCharsets.US_ASCII)))
            throw new BusinessException(ErrorCode.RESOURCE_NOT_VISIBLE);
        User user = users.findById(requesterId);
        if (user == null || user.isDisabled() || user.isLockedAt(java.time.OffsetDateTime.now()) ||
                user.getAuthVersion() != version) throw new BusinessException(ErrorCode.RESOURCE_NOT_VISIBLE);
        Set<String> granted = Set.copyOf(permissions.findPermissionCodesByRole(user.getRoleCode()));
        if (!granted.contains("hr:contract:read")) throw new BusinessException(ErrorCode.RESOURCE_NOT_VISIBLE);
        return new CurrentUser(user.getId(), user.getUsername(), user.getRealName(), user.getRoleCode(),
                user.getDepartmentId(), user.getTeamId(), granted);
    }

    private String sign(Long employeeId, Long fileId, Long requesterId, int version, long expires) {
        String payload = employeeId + ":" + fileId + ":" + requesterId + ":" + version + ":" + expires;
        try {
            Mac mac = Mac.getInstance("HmacSHA256");
            mac.init(new SecretKeySpec(key, "HmacSHA256"));
            return Base64.getUrlEncoder().withoutPadding().encodeToString(
                    mac.doFinal(payload.getBytes(StandardCharsets.UTF_8)));
        } catch (java.security.GeneralSecurityException exception) {
            throw new BusinessException(ErrorCode.INTERNAL_ERROR);
        }
    }
}
