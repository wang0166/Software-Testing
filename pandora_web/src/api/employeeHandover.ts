import { ApiError, request } from './http';

interface EmployeeHandover {
  id: string;
  originalUserId: string;
  recipientId: string;
  status: 'PENDING' | 'COMPLETED';
}

export interface EmployeeDisableCheck {
  pendingTaskCount: number;
  handover: (EmployeeHandover & { recipientName: string }) | null;
}

function isHandoverId(value: string) {
  return /^[1-9]\d*$/.test(value);
}

function responseId(value: unknown) {
  return typeof value === 'string' || (typeof value === 'number' && Number.isSafeInteger(value)) ? String(value) : '';
}

function parseHandover(value: unknown, userId: string): EmployeeHandover {
  if (!value || typeof value !== 'object') throw new Error('交接响应缺少有效记录');
  const row = value as Record<string, unknown>;
  const id = responseId(row.id);
  const originalUserId = responseId(row.originalUserId);
  const recipientId = responseId(row.recipientId);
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

export async function getEmployeeDisableCheck(userId: string): Promise<EmployeeDisableCheck> {
  const path = '/users/' + encodeURIComponent(userId) + '/disable-check';
  const data = await request<unknown>(path, { cache: 'no-store' }).catch(error => {
    if (error instanceof ApiError && [404, 405, 501].includes(error.httpStatus)) {
      throw new Error('无法使用停用预检接口，请确认后端版本或员工是否仍存在。');
    }
    throw error;
  });
  if (!data || typeof data !== 'object') throw new Error('停用预检返回的数据不完整');
  const row = data as Record<string, unknown>;
  const count = row.pendingTaskCount;
  if (responseId(row.userId) !== userId || !isHandoverId(userId) || typeof count !== 'number' || !Number.isSafeInteger(count) || count < 0) {
    throw new Error('停用预检返回的员工编号或任务数量无效');
  }
  if (row.handover === null) return { pendingTaskCount: count, handover: null };

  const handover = parseHandover(row.handover, userId);
  const recipientName = (row.handover as Record<string, unknown>).recipientName;
  if (typeof recipientName !== 'string' || !recipientName.trim()) throw new Error('交接记录缺少接收人姓名');
  return { pendingTaskCount: count, handover: { ...handover, recipientName: recipientName.trim() } };
}
