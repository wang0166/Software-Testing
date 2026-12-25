import { useState } from 'react';
import { api } from '../api/client';
import { directory, isMasked, type Candidate, type Customer } from '../api/directory';
import { Empty } from '../components/ui';
import { useAsync } from '../hooks/hooks';
import { Candidates, Editor, Loaded } from './DirectoryView';
import { originalText } from './CrmView';

function canReadSensitive() { return api.permissions().some(p => p === 'crm:sensitive:read' || p === 'CRM_SENSITIVE_READ'); }
export function masked(value?: string | null) {
  if (!value) return '—';
  return canReadSensitive() || isMasked(value) ? value : '已隐藏';
}
type EditProps = { close: () => void; saved: (value: Customer) => void };
export function CustomerChangeEditor({ current, close, submitted }: {
  current: Customer; close: () => void; submitted: () => void;
}) {
  const [name, setName] = useState(current.name);
  return <Editor title="申请修改客户资料" close={close} submit="提交创始人审核" save={async () => {
    await directory.requestChange(current, name);
    submitted();
  }}>
    <label>客户姓名<input className="pd-input" required maxLength={200} value={name} onChange={e => setName(e.target.value)} /></label>
    <p className="pd-hint">创始人审核通过后更新客户档案。</p>
  </Editor>;
}

// 后端商城候选目前以会员编号充当 label；用商城会员接口换回 B/D 列展示，查不到时也不露出内部编号。
async function mallCandidate(item: Candidate): Promise<Candidate> {
  if (item.label !== item.id) return item;
  const hidden = { ...item, label: '商城会员（名称缺失）', detail: '已核验归属' };
  try {
    const found = (await directory.members({ keyword: item.id }, 1)).items.find(member => member.memberId === item.id);
    if (!found) return hidden;
    const name = found.userName ?? (found.memberName !== item.id ? found.memberName : null);
    const note = found.memberNote === undefined ? '' : '会员备注：' + originalText(found.memberNote);
    return { ...item, label: name || '商城会员（名称缺失）', detail: [note, '已核验归属'].filter(Boolean).join(' · ') };
  } catch {
    return hidden;
  }
}

export function Assignment({ current, close, saved }: EditProps & { current: Customer }) {
  const [selected, setSelected] = useState<Candidate[]>([]);
  const save = async () => {
    if (!selected.length) throw new Error('请选择候选项');
    saved(await directory.link(current.id, 'MALL', selected[0].id));
  };
  const load = async (keyword: string, page: number) => {
    const result = await directory.candidates(current.id, 'MALL', keyword, page);
    return { ...result, items: await Promise.all(result.items.map(mallCandidate)) };
  };
  return <Editor title={'关联商城会员 · ' + current.name} close={close} save={save} submit="确认关联">
    <p className="pd-hint">仅列出后端已核验属于该客户的候选项，再次点击已选项可取消。</p>
    <Candidates load={load} selected={selected}
      choose={item => setSelected(selected.some(s => s.id === item.id) ? [] : [item])} />
  </Editor>;
}

export function Contacts({ id }: { id: string }) {
  const list = useAsync(() => directory.contacts(id), [id]);
  return <Loaded result={list}>{items => items.length ? <ul className="pd-crm-history">{items.map(item => <li key={item.id}>
      <div className="pd-actions"><b>{item.name}</b> {item.position}
        {item.status === 'INACTIVE' ? <span className="pd-crm-status">已停用</span> : item.isPrimary && <span className="pd-crm-status approved">主要联系人</span>}

      </div>
      <small>电话 {masked(item.phone)}　邮箱 {masked(item.email)}</small><p>{item.note}</p>
    </li>)}</ul> : <Empty title="暂无联系人" />}</Loaded>;
}
