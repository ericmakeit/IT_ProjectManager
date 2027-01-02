<script setup lang="ts">
import { RouterLink } from 'vue-router'
import type { MenuTreeNode } from '@/utils/menuTree'

defineProps<{
  node: MenuTreeNode
  depth?: number
}>()
</script>

<template>
  <li class="menu-tree__item">
    <RouterLink
      v-if="node.menuType === 'MENU'"
      class="menu-tree__link"
      :to="node.menuPath"
      :style="{ paddingLeft: `${12 + (depth ?? 0) * 16}px` }"
    >
      {{ node.menuTitle }}
    </RouterLink>
    <div
      v-else
      class="menu-tree__group"
      :style="{ paddingLeft: `${12 + (depth ?? 0) * 16}px` }"
    >
      {{ node.menuTitle }}
    </div>
    <ul v-if="node.children.length" class="menu-tree__children">
      <MenuTreeItem
        v-for="child in node.children"
        :key="String(child.menuNo)"
        :node="child"
        :depth="(depth ?? 0) + 1"
      />
    </ul>
  </li>
</template>

<style scoped>
.menu-tree__item {
  list-style: none;
}
.menu-tree__link,
.menu-tree__group {
  display: flex;
  align-items: center;
  min-height: 32px;
  padding-right: 12px;
  border-radius: var(--radius-sm);
  font-size: 13px;
  line-height: 20px;
  text-decoration: none;
  color: var(--label-body);
}
.menu-tree__group {
  font-weight: 600;
  color: var(--label);
}
.menu-tree__link:hover {
  background: var(--bg-hover);
  color: var(--label);
}
.menu-tree__link.router-link-active {
  background: var(--info-bg);
  color: var(--accent-text);
  font-weight: 600;
}
.menu-tree__children {
  margin: 0;
  padding: 0;
}
</style>
