import type { BackendMenu } from '@/types/menu'

export interface MenuTreeNode extends BackendMenu {
  children: MenuTreeNode[]
}

/** 按设计说明 §7.7 第 6 步组装菜单树；父级缺失时向上回溯，避免节点丢失 */
export function buildMenuTree(menus: BackendMenu[]): MenuTreeNode[] {
  const visible = menus.filter(
    (menu) =>
      menu.menuType !== 'BUTTON' &&
      menu.status !== 'DISABLED' &&
      (menu.isShow === 1 || menu.isShow === true),
  )

  const byNo = new Map<string, BackendMenu>()
  const nodes = new Map<string, MenuTreeNode>()
  for (const menu of visible) {
    const no = String(menu.menuNo)
    byNo.set(no, menu)
    nodes.set(no, { ...menu, children: [] })
  }

  const roots: MenuTreeNode[] = []
  for (const menu of visible) {
    const node = nodes.get(String(menu.menuNo))
    if (!node) continue

    let parentNo = String(menu.parentNo)
    const seen = new Set<string>([String(menu.menuNo)])
    let attached = false

    while (parentNo !== '0') {
      if (seen.has(parentNo)) break // 循环引用，提升为根
      seen.add(parentNo)
      const parentNode = nodes.get(parentNo)
      if (parentNode) {
        parentNode.children.push(node)
        attached = true
        break
      }
      const parentMenu = byNo.get(parentNo)
      parentNo = parentMenu ? String(parentMenu.parentNo) : '0'
    }

    if (!attached) roots.push(node)
  }

  const sortRecursively = (list: MenuTreeNode[]): void => {
    list.sort((a, b) => a.sortNo - b.sortNo)
    for (const item of list) sortRecursively(item.children)
  }
  sortRecursively(roots)
  return roots
}
