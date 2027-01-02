import { createApp } from 'vue'
import { createPinia } from 'pinia'
import 'element-plus/dist/index.css'
import '@/styles/element-theme.scss'
import '@/styles/tokens.css'
import '@/styles/base.css'
import App from '@/App.vue'
import { router } from '@/router'
import { permDirective } from '@/directives/perm'
import { setUnauthorizedHandler } from '@/api/client'
import { useAppStore } from '@/stores/app'
import { usePermissionStore } from '@/stores/permission'

const app = createApp(App)
const pinia = createPinia()
app.use(pinia)

useAppStore().initTheme()

setUnauthorizedHandler(() => {
  usePermissionStore().reset(router)
  void router.replace({ name: 'login' })
})

app.directive('perm', permDirective)
app.use(router)
app.mount('#app')
