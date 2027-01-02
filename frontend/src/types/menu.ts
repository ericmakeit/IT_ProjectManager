/** 与 sys_menu / sys_button 后端下发结构对齐（设计说明 §7.6、§7.7） */
export type MenuType = 'DIR' | 'MENU' | 'BUTTON'
export type ButtonOperation = 'VIEW' | 'ADD' | 'EDIT' | 'DELETE' | 'APPROVE' | 'EXPORT'

export interface BackendMenu {
  id?: number
  menuNo: number | string
  menuTitle: string
  menuName?: string | null
  menuPath: string
  parentNo: number | string
  sortNo: number
  isShow: number | boolean
  menuIcon?: string | null
  menuType: MenuType
  componentPath?: string | null
  permCode?: string | null
  status?: 'ENABLED' | 'DISABLED'
  children?: BackendMenu[]
}

export interface BackendButton {
  buttonCode?: string
  buttonName?: string
  menuNo?: number | string
  operationType?: ButtonOperation
  permCode: string
  status?: 'ENABLED' | 'DISABLED'
}

export interface PermissionPayload {
  menus: BackendMenu[]
  buttons?: BackendButton[]
  /** 后端亦可仅下发权限码清单 */
  permCodes?: string[]
  dataScope?: 'ALL' | 'PROJECT' | 'SELF'
}
