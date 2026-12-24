import { useState } from 'react';
import { api } from '../api/client';
import { directory, isMasked, type Candidate, type Contact, type Customer, type CustomerDraft } from '../api/directory';
import { Empty, useToast } from '../components/ui';
import { useAsync } from '../hooks/hooks';
import { Candidates, Editor, Loaded, provided } from './DirectoryView';
import { ProfileFooterActions } from './ProfileFooter';
import { originalText } from './CrmView';

function canReadSensitive() { return api.permissions().some(p => p === 'crm:sensitive:read' || p === 'CRM_SENSITIVE_READ'); }
export function masked(value?: string | null) {
  if (!value) return '—';
  return canReadSensitive() || isMasked(value) ? value : '已隐藏';
}
type EditProps = { close: () => void; saved: (value: Customer) => void };
// 客户表单只编辑模板已有字段；模板外的历史字段不再展示，编辑时由接口层保留原值。
// name 是客户姓名（档案识别与导入匹配），userName 是商城用户名称（模板 B 列），两者必须分开编辑和提交。
export function CustomerEditor({ current, close, saved }: EditProps & { current?: Customer }) {
  const showUserName = !!current && provided(current, 'userName');
  const showMemberNote = !!current && provided(current, 'memberNote');
  const [draft, setDraft] = useState<CustomerDraft>(() => ({
    name: current?.name ?? '',
    memberExpiresAt: current?.memberExpiresAt ?? '',
    ...(showUserName ? { userName: current?.userName ?? '' } : {}),
  }));
  const change = (key: 'name' | 'userName' | 'memberExpiresAt', value: string) => setDraft({ ...draft, [key]: value });
  const save = async () => {
    if (!draft.name.trim()) throw new Error('请填写客户姓名');
    saved(await directory.saveCustomer(draft, current));
  };
  return <Editor title={current ? '编辑客户' : '新增客户'} close={close} save={save} submit={current ? '保存修改' : '确认新增'}>
    {!current && <p className="pd-notice" role="status">新增客户暂不可用：后端仍要求额外的必填资料，暂不支持仅按客户姓名建档；需后端支持后再新增。</p>}
    <div className="pd-directory-grid">
      <label>客户姓名<input className="pd-input" required maxLength={200} value={draft.name} onChange={e => change('name', e.target.value)} /></label>
      {showUserName && <label>用户名称<input className="pd-input" maxLength={200} value={draft.userName ?? ''} onChange={e => change('userName', e.target.value)} /></label>}
      <label>会员到期日<input className="pd-input" type="date" value={draft.memberExpiresAt ?? ''} onChange={e => change('memberExpiresAt', e.target.value)} /></label>
      {showMemberNote && <label>会员备注<input className="pd-input" readOnly value={originalText(current?.memberNote)} /></label>}
    </div>
    <p className="pd-hint">客户姓名用于档案识别和导入匹配；用户名称对应商城用户名称，修改用户名称不会改动客户姓名。</p>
    {current && <p className="pd-hint">保存时不会清空或改写未展示的历史资料；接口未返回的商城字段不展示也不补造。</p>}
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
  const [draft, setDraft] = useState<Contact>();
  const toast = useToast();
  const sensitive = canReadSensitive();
  return <>
    <ProfileFooterActions>
      <button className="pd-btn primary" type="button" onClick={() => setDraft({ name: '', isPrimary: false, status: 'ACTIVE' })}>新增联系人</button>
    </ProfileFooterActions>
    <Loaded result={list}>{items => items.length ? <ul className="pd-crm-history">{items.map(item => <li key={item.id}>
      <div className="pd-actions"><b>{item.name}</b> {item.position}
        {item.status === 'INACTIVE' ? <span className="pd-crm-status">已停用</span> : item.isPrimary && <span className="pd-crm-status approved">主要联系人</span>}
        <button className="pd-btn text" onClick={() => setDraft(item)}>编辑联系人</button>
      </div>
      <small>电话 {masked(item.phone)}　邮箱 {masked(item.email)}</small><p>{item.note}</p>
    </li>)}</ul> : <Empty title="暂无联系人" />}</Loaded>
    {draft && <Editor title={draft.id ? '编辑联系人' : '新增联系人'} close={() => setDraft(undefined)} submit="保存联系人" save={async () => {
      await directory.saveContact(id, draft, sensitive);
      setDraft(undefined); list.reload(); toast.push('ok', '联系人已保存');
    }}>
      <div className="pd-directory-grid">
        <label>联系人姓名<input className="pd-input" required maxLength={100} value={draft.name} onChange={e => setDraft({ ...draft, name: e.target.value })} /></label>
        <label>职务<input className="pd-input" maxLength={100} value={draft.position ?? ''} onChange={e => setDraft({ ...draft, position: e.target.value })} /></label>
        {sensitive && !isMasked(draft.phone) && <label>电话<input className="pd-input" type="tel" pattern="[0-9+\(\) \-]{6,24}" maxLength={24} value={draft.phone ?? ''} onChange={e => setDraft({ ...draft, phone: e.target.value })} /></label>}
        {sensitive && !isMasked(draft.email) && <label>邮箱<input className="pd-input" type="email" maxLength={200} value={draft.email ?? ''} onChange={e => setDraft({ ...draft, email: e.target.value })} /></label>}
        <label>联系人状态<select className="pd-select" value={draft.status} onChange={e => setDraft({ ...draft, status: e.target.value as Contact['status'] })}>
          <option value="ACTIVE">启用</option><option value="INACTIVE">停用</option></select></label>
        <label>主要联系人<select className="pd-select" disabled={draft.status === 'INACTIVE'} value={String(draft.status === 'ACTIVE' && draft.isPrimary)} onChange={e => setDraft({ ...draft, isPrimary: e.target.value === 'true' })}>
          <option value="false">否</option><option value="true">是</option></select></label>
      </div>
      <label>备注<textarea className="pd-input" maxLength={500} value={draft.note ?? ''} onChange={e => setDraft({ ...draft, note: e.target.value })} /></label>
    </Editor>}
  </>;
}
