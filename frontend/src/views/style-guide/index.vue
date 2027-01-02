<script setup lang="ts">
import { ref } from 'vue'
import { ElButton, ElInput, ElTable, ElTableColumn } from 'element-plus'
import { formatMoney, formatQty } from '@/utils/format'

const specimen = ref('设计系统示例输入')
const rows = [
  { name: '格式示例 A', amount: '123456.78', qty: '915.25', status: '草稿' },
  { name: '格式示例 B', amount: '9876.50', qty: '120.0000', status: '已生效' },
]

const badgeStyles: Record<string, { bg: string; text: string; icon: string }> = {
  草稿: { bg: 'var(--info-bg)', text: 'var(--info-text)', icon: '●' },
  待审批: { bg: 'var(--warning-bg)', text: 'var(--warning-text)', icon: '◷' },
  已生效: { bg: 'var(--success-bg)', text: 'var(--success-text)', icon: '✓' },
  已冻结: { bg: 'var(--info-bg)', text: 'var(--info-text)', icon: '▣' },
  超领: { bg: 'var(--danger-bg)', text: 'var(--danger-text)', icon: '▲' },
}
</script>

<template>
  <div class="guide">
    <header class="guide__header">
      <h1 class="type-display">样式指南</h1>
      <p class="type-sub">设计令牌与基础组件实际效果 · 仅开发环境可访问</p>
    </header>

    <section class="guide__section" aria-labelledby="guide-type">
      <h2 id="guide-type" class="type-h2">排版</h2>
      <div class="guide__stack">
        <p class="type-display">大标题 28px / 34px · 600</p>
        <p class="type-h1">标题 1　22px / 28px · 600</p>
        <p class="type-h2">标题 2　18px / 24px · 600</p>
        <p class="type-h3">标题 3　16px / 22px · 600</p>
        <p class="type-body">正文 13px / 20px · 400，表格、表单与正文统一字号</p>
        <p class="type-sub">次要 12px / 18px · 400，辅助说明与表头</p>
        <p class="type-min">最小 11px / 14px · 400，时间戳与脚注下限</p>
      </div>
    </section>

    <section class="guide__section" aria-labelledby="guide-button">
      <h2 id="guide-button" class="type-h2">按钮</h2>
      <div class="guide__row">
        <ElButton type="primary">主操作</ElButton>
        <ElButton>次要操作</ElButton>
        <ElButton type="danger">危险操作</ElButton>
        <ElButton disabled>不可用</ElButton>
      </div>
    </section>

    <section class="guide__section" aria-labelledby="guide-form">
      <h2 id="guide-form" class="type-h2">表单</h2>
      <div class="guide__form">
        <label class="guide__label" for="guide-input">示例字段</label>
        <ElInput id="guide-input" v-model="specimen" />
        <p class="type-sub">控件高度 32px · 圆角 14px · 占位符对比度 ≥ 4.5:1</p>
      </div>
    </section>

    <section class="guide__section" aria-labelledby="guide-badge">
      <h2 id="guide-badge" class="type-h2">状态徽标</h2>
      <div class="guide__row">
        <span
          v-for="(style, label) in badgeStyles"
          :key="label"
          class="guide__badge"
          :style="{ background: style.bg, color: style.text }"
        >
          <span aria-hidden="true">{{ style.icon }}</span>
          <span>{{ label }}</span>
        </span>
      </div>
      <p class="type-sub">浅底 + 深字 + 前置图标 + 文字，状态不只靠颜色表达</p>
    </section>

    <section class="guide__section" aria-labelledby="guide-table">
      <h2 id="guide-table" class="type-h2">表格与数值格式</h2>
      <ElTable :data="rows" stripe>
        <ElTableColumn prop="name" label="示例列" />
        <ElTableColumn label="金额（2 位）" class-name="col-money">
          <template #default="{ row }">{{ formatMoney(row.amount) }}</template>
        </ElTableColumn>
        <ElTableColumn label="数量（4 位）" class-name="col-qty">
          <template #default="{ row }">{{ formatQty(row.qty) }}</template>
        </ElTableColumn>
        <ElTableColumn label="状态">
          <template #default="{ row }">
            <span
              class="guide__badge"
              :style="{
                background: badgeStyles[row.status]?.bg,
                color: badgeStyles[row.status]?.text,
              }"
            >
              <span aria-hidden="true">{{ badgeStyles[row.status]?.icon }}</span>
              <span>{{ row.status }}</span>
            </span>
          </template>
        </ElTableColumn>
      </ElTable>
      <p class="type-sub">金额与数量右对齐 + 千分位 + tabular-nums；上表为格式示例，非业务数据</p>
    </section>

    <section class="guide__section" aria-labelledby="guide-token">
      <h2 id="guide-token" class="type-h2">语义色令牌</h2>
      <div class="guide__row">
        <div v-for="name in ['accent-fill', 'success-fill', 'warning-fill', 'danger-fill', 'info-fill']" :key="name" class="guide__swatch">
          <span class="guide__chip" :style="{ background: `var(--${name})` }" aria-hidden="true" />
          <span class="type-min">--{{ name }}</span>
        </div>
      </div>
    </section>
  </div>
</template>

<style scoped>
.guide {
  max-width: 960px;
  margin: 0 auto;
  padding: 40px 24px 64px;
}
.guide__header {
  display: flex;
  flex-direction: column;
  gap: var(--space-2);
  padding-bottom: var(--space-6);
}
.guide__section {
  padding: var(--space-6) 0;
  border-top: 0.5px solid var(--separator);
}
.guide__section > h2 {
  margin-bottom: var(--space-4);
}
.guide__stack,
.guide__form {
  display: flex;
  flex-direction: column;
  align-items: flex-start;
  gap: var(--space-3);
}
.guide__form {
  max-width: 320px;
}
.guide__label {
  font-weight: 500;
  color: var(--label);
}
.guide__row {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: var(--space-3);
}
.guide__badge {
  display: inline-flex;
  align-items: center;
  gap: var(--space-1);
  min-height: 28px;
  padding: 0 10px;
  border-radius: var(--radius-sm);
  font-size: 12px;
  font-weight: 500;
}
.guide__swatch {
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: var(--space-2);
}
.guide__chip {
  display: block;
  width: 64px;
  height: 28px;
  border-radius: var(--radius-sm);
}
</style>
