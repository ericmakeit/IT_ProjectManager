package com.zukee.itpm.migration;

/**
 * 判定是否激活受控独立迁移配置文件。
 */
public final class MigrationProfile {

    public static final String PROFILE = "migrate";
    private static final String PROPERTY = "spring.profiles.active";
    private static final String ARG_PREFIX = "--" + PROPERTY + "=";

    private MigrationProfile() {}

    public static boolean isActive(String[] args) {
        if (containsMigrate(System.getenv("SPRING_PROFILES_ACTIVE"))) {
            return true;
        }
        if (containsMigrate(System.getProperty(PROPERTY))) {
            return true;
        }
        if (args != null) {
            for (String arg : args) {
                if (arg != null && arg.startsWith(ARG_PREFIX)
                        && containsMigrate(arg.substring(ARG_PREFIX.length()))) {
                    return true;
                }
            }
        }
        return false;
    }

    static boolean containsMigrate(String profiles) {
        if (profiles == null || profiles.isBlank()) {
            return false;
        }
        for (String profile : profiles.split(",")) {
            if (PROFILE.equals(profile.trim())) {
                return true;
            }
        }
        return false;
    }
}
