<script setup lang="ts">
/** 原创几何工程线稿标识：以制图框、基准轴与三节点路径表达项目协同与结构管控 */
</script>

<template>
  <svg
    class="brand-mark"
    viewBox="0 0 56 56"
    fill="none"
    xmlns="http://www.w3.org/2000/svg"
    aria-hidden="true"
    focusable="false"
  >
    <!-- 制图框与四角裁切标记 -->
    <rect x="4.5" y="4.5" width="47" height="47" rx="10" stroke="currentColor" stroke-opacity="0.28" stroke-width="1.25" />
    <path d="M4.5 18V13.5A9 9 0 0 1 13.5 4.5H18" stroke="currentColor" stroke-opacity="0.7" stroke-width="1.25" stroke-linecap="round" />
    <path d="M38 4.5H42.5A9 9 0 0 1 51.5 13.5V18" stroke="currentColor" stroke-opacity="0.7" stroke-width="1.25" stroke-linecap="round" />
    <path d="M51.5 38V42.5A9 9 0 0 1 42.5 51.5H38" stroke="currentColor" stroke-opacity="0.7" stroke-width="1.25" stroke-linecap="round" />
    <path d="M18 51.5H13.5A9 9 0 0 1 4.5 42.5V38" stroke="currentColor" stroke-opacity="0.7" stroke-width="1.25" stroke-linecap="round" />

    <!-- 基准轴与刻度 -->
    <path d="M11 28H45M28 11V45" stroke="currentColor" stroke-opacity="0.22" stroke-width="1" stroke-dasharray="2 3" />
    <path d="M11 25.5V30.5M45 25.5V30.5M25.5 11H30.5M25.5 45H30.5" stroke="currentColor" stroke-opacity="0.45" stroke-width="1" stroke-linecap="round" />

    <!-- 结构路径：规划 → 核算 → 交付 -->
    <path d="M16 38L28 26L40 18" stroke="var(--accent-fill)" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round" />
    <path d="M16 38H28V26" stroke="currentColor" stroke-opacity="0.55" stroke-width="1.25" stroke-linecap="round" stroke-linejoin="round" />
    <path d="M28 26H40V18" stroke="currentColor" stroke-opacity="0.35" stroke-width="1" stroke-dasharray="2 2.5" />

    <circle cx="16" cy="38" r="3" fill="var(--bg-cell)" stroke="currentColor" stroke-width="1.5" />
    <circle cx="28" cy="26" r="3.25" fill="var(--bg-cell)" stroke="var(--accent-fill)" stroke-width="1.75" />
    <circle cx="40" cy="18" r="3" fill="var(--bg-cell)" stroke="currentColor" stroke-width="1.5" />
  </svg>
</template>

<style scoped>
.brand-mark {
  display: block;
  width: 48px;
  height: 48px;
  color: var(--label);
  flex: none;
}
</style>
