<script setup lang="ts">
/** 纯装饰工程线稿底纹：几何构造线与基准刻度，不含业务数据 */
</script>

<template>
  <svg
    class="draft-bg"
    viewBox="0 0 1440 900"
    preserveAspectRatio="xMidYMid slice"
    fill="none"
    xmlns="http://www.w3.org/2000/svg"
    aria-hidden="true"
    focusable="false"
  >
    <g stroke="var(--separator)" stroke-opacity="0.42" stroke-width="1">
      <!-- 结构网格（两组发丝线，保留大量留白） -->
      <path d="M0 140H1440M0 320H1440M0 580H1440M0 760H1440" />
      <path d="M180 0V900M420 0V900M1020 0V900M1260 0V900" />
      <!-- 构造圆弧与基准线 -->
      <circle cx="1020" cy="320" r="196" />
      <circle cx="1020" cy="320" r="118" stroke-dasharray="3 7" />
      <path d="M824 320H1216M1020 124V516" stroke-dasharray="4 8" />
      <path d="M180 760L1020 320L1260 140" />
      <path d="M180 580L420 580L420 320" />
      <!-- 边侧刻度 -->
      <path d="M170 140H190M170 320H190M170 580H190M170 760H190" />
      <path d="M410 310H430M410 570H430M1010 310H1030M1250 130H1270" />
    </g>
    <g fill="var(--accent-fill)" fill-opacity="0.5">
      <circle cx="1020" cy="320" r="2.5" />
      <circle cx="420" cy="320" r="2.5" />
      <circle cx="420" cy="580" r="2.5" />
    </g>
  </svg>
</template>

<style scoped>
.draft-bg {
  position: absolute;
  inset: 0;
  width: 100%;
  height: 100%;
  pointer-events: none;
  user-select: none;
}
</style>
