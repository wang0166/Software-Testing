import { createContext, useContext, type ReactNode } from 'react';
import { createPortal } from 'react-dom';

// 将各标签页的操作按钮统一渲染到客户档案弹窗底部操作栏，避免在标签页下方单独占一行。
const FooterTarget = createContext<HTMLElement | null>(null);
export const ProfileFooterProvider = FooterTarget.Provider;

export function ProfileFooterActions({ children }: { children: ReactNode }) {
  const target = useContext(FooterTarget);
  return target ? createPortal(children, target) : null;
}
