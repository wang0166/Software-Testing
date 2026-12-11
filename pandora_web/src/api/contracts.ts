import { API_BASE, isMock, request, requestPage, type PageData } from './http';

export interface ContractFile {
  id: number;
  employeeId: number;
  fileName: string;
  uploadedAt: string;
  status: 'PENDING' | 'ARCHIVED' | 'SUPPLEMENT_REQUIRED';
  archiveStatus: string;
  uploadedBy: number;
  uploadedByName: string;
  reviewedBy: number | null;
  reviewedByName: string | null;
  reviewedAt: string | null;
  reviewNote: string | null;
  version: number;
  downloadUrl: string;
}

const demoPending: ContractFile[] = [{
  id: 1, employeeId: 12, fileName: '劳动合同_演示件.pdf',
  uploadedAt: '2026-12-11T09:00:00+08:00', status: 'PENDING', archiveStatus: 'PENDING',
  uploadedBy: 12, uploadedByName: '林小满', reviewedBy: null, reviewedByName: null,
  reviewedAt: null, reviewNote: null, version: 0, downloadUrl: '',
}];

export const contracts = {
  async pending(page = 1): Promise<PageData<ContractFile>> {
    if (isMock()) return { items: demoPending.slice((page - 1) * 20, page * 20), total: demoPending.length, page, size: 20 };
    return requestPage<ContractFile>(`/hr/contracts/pending?page=${page}&size=20`);
  },
  async review(file: ContractFile, decision: 'APPROVE' | 'REJECT', reason: string): Promise<ContractFile> {
    if (isMock()) {
      const index = demoPending.findIndex(item => item.id === file.id && item.version === file.version);
      if (index < 0) throw new Error('材料已由其他人处理，请刷新列表');
      const [record] = demoPending.splice(index, 1);
      return { ...record, status: decision === 'APPROVE' ? 'ARCHIVED' : 'SUPPLEMENT_REQUIRED',
        reviewedBy: 19, reviewedByName: '管理员', reviewedAt: new Date().toISOString(),
        reviewNote: reason, version: record.version + 1 };
    }
    return request<ContractFile>(`/hr/employees/${file.employeeId}/contracts/${file.id}/review`, {
      method: 'POST', body: JSON.stringify({ version: file.version, decision, reason }),
    });
  },
  fileUrl(file: ContractFile): string {
    if (!file.downloadUrl) return '';
    return /^https?:\/\//i.test(file.downloadUrl) ? file.downloadUrl : `${API_BASE}${file.downloadUrl}`;
  },
};
