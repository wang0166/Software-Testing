import { request } from './http';

interface EmployeeHandover {
  id: string;
  originalUserId: string;
  recipientId: string;
  status: 'PENDING' | 'COMPLETED';
}

export function isHandoverId(value: string) {
  return /^[1-9]\d*$/.test(value);
}

function parseHandover(value: unknown, userId: string): EmployeeHandover {
  if (!value || typeof value !== 'object') throw new Error('交接响应缺少有效记录');
  const row = value as Record<string, unknown>;
  const id = String(row.id);
  const originalUserId = String(row.originalUserId);
  const recipientId = String(row.recipientId);
  const status = row.status;
  if (![id, originalUserId, recipientId].every(isHandoverId) || (status !== 'PENDING' && status !== 'COMPLETED')) {
    throw new Error('交接响应缺少有效单号、员工编号或状态');
  }
  if (originalUserId !== userId) throw new Error('交接单不属于当前员工');
  return { id, originalUserId, recipientId, status };
}

export async function startEmployeeHandover(userId: string, recipientId: string) {
  const recipient = Number(recipientId);
  if (!isHandoverId(recipientId) || !Number.isSafeInteger(recipient) || recipientId === userId) {
    throw new Error('请选择有效的交接接收人');
  }
  const data = await request<unknown>('/users/' + encodeURIComponent(userId) + '/handover', {
    method: 'POST', body: JSON.stringify({ recipientId: recipient }),
  });
  const handover = parseHandover(data, userId);
  if (handover.recipientId !== recipientId) throw new Error('交接记录的接收人与选择不一致');
  return handover;
}

export async function getEmployeeHandover(id: string, userId: string) {
  const data = await request<unknown>('/employee-handovers/' + encodeURIComponent(id), { cache: 'no-store' });
  const handover = parseHandover(data, userId);
  if (handover.id !== id) throw new Error('返回的交接单号与查询不一致');
  return handover;
}
