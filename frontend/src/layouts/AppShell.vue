<script setup lang="ts">
import { computed } from 'vue'
import { RouterView } from 'vue-router'
import MenuTreeItem from '@/components/MenuTreeItem.vue'
import { usePermissionStore } from '@/stores/permission'

const permission = usePermissionStore()
const menuTree = computed(() => permission.menuTree)
</script>

<template>
  <div class="app-shell">
    <aside v-if="menuTree.length > 0" class="app-shell__sidebar glass" aria-label="主导航">
      <nav aria-label="业务菜单">
        <ul class="app-shell__menu">
          <MenuTreeItem
            v-for="node in menuTree"
            :key="String(node.menuNo)"
            :node="node"
          />
        </ul>
      </nav>
    </aside>
    <main id="main-content" class="app-shell__main">
      <RouterView />
    </main>
  </div>
</template>

<style scoped>
.app-shell {
  display: flex;
  min-height: 100vh;
  min-height: 100dvh;
  background: var(--bg-grouped);
}
.app-shell__sidebar {
  width: 228px;
  flex: 0 0 228px;
  padding: 20px 8px;
}
.app-shell__menu {
  margin: 0;
  padding: 0;
}
.app-shell__main {
  flex: 1 1 auto;
  min-width: 0;
  padding: 24px 32px;
  background: var(--bg);
}
@media (max-width: 900px) {
  .app-shell {
    flex-direction: column;
  }
  .app-shell__sidebar {
    width: 100%;
    flex: 0 0 auto;
    padding: 12px 8px;
  }
  .app-shell__main {
    padding: 16px;
  }
}
</style>
