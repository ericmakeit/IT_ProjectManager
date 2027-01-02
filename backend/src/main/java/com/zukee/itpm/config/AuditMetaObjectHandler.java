package com.zukee.itpm.config;

import com.baomidou.mybatisplus.core.handlers.MetaObjectHandler;
import java.time.LocalDateTime;
import org.apache.ibatis.reflection.MetaObject;
import org.springframework.security.core.Authentication;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.stereotype.Component;

/**
 * 审计字段自动填充：created_by / created_at / updated_by / updated_at。
 * 未认证上下文（如迁移与内部任务）仅填时间，创建人与修改人保持空值，不写入默认账号。
 */
@Component
public class AuditMetaObjectHandler implements MetaObjectHandler {

    private static final String CREATED_BY = "createdBy";
    private static final String CREATED_AT = "createdAt";
    private static final String UPDATED_BY = "updatedBy";
    private static final String UPDATED_AT = "updatedAt";

    @Override
    public void insertFill(MetaObject metaObject) {
        LocalDateTime now = LocalDateTime.now();
        strictInsertFill(metaObject, CREATED_AT, LocalDateTime.class, now);
        strictInsertFill(metaObject, UPDATED_AT, LocalDateTime.class, now);
        Long actor = currentActor();
        if (actor != null) {
            strictInsertFill(metaObject, CREATED_BY, Long.class, actor);
            strictInsertFill(metaObject, UPDATED_BY, Long.class, actor);
        }
    }

    @Override
    public void updateFill(MetaObject metaObject) {
        strictUpdateFill(metaObject, UPDATED_AT, LocalDateTime.class, LocalDateTime.now());
        Long actor = currentActor();
        if (actor != null) {
            strictUpdateFill(metaObject, UPDATED_BY, Long.class, actor);
        }
    }

    private Long currentActor() {
        Authentication auth = SecurityContextHolder.getContext().getAuthentication();
        if (auth == null || !auth.isAuthenticated()) {
            return null;
        }
        Object principal = auth.getPrincipal();
        if (principal instanceof Number number) {
            return number.longValue();
        }
        return null;
    }
}
