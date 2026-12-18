import { useState } from 'react';
import { api } from '../api/client';
import { directory, isMasked, type Candidate, type Contact, type Customer, type CustomerDraft, type LinkType } from '../api/directory';
import { Empty, useToast } from '../components/ui';
import { useAsync } from '../hooks/hooks';
import { Candidates, Editor, Loaded } from './DirectoryView';

function canReadSensitive() { return api.permissions().some(p => p === 'crm:sensitive:read' || p === 'CRM_SENSITIVE_READ'); }
export function masked(value?: string) {
  if (!value) return '—';
  return canReadSensitive() || isMasked(value) ? value : '已隐藏';
}
type EditProps = { close: () => void; saved: (value: Customer) => void };
export function CustomerEditor({ current, close, saved }: EditProps & { current?: Customer }) {
  const [draft, setDraft] = useState<CustomerDraft>(current ?? { name: '', category: 'PERSON', business: '', memberTier: '普通客户' });
  const [check, setCheck] = useState<Awaited<ReturnType<typeof directory.duplicates>>>();
  const sensitive = canReadSensitive();
  const change = (key: keyof CustomerDraft, value: string) => {
    setDraft({ ...draft, [key]: value, ...(key === 'duplicateOverrideReason' ? {} : { duplicateOverrideReason: undefined }) });
    if (key !== 'duplicateOverrideReason') setCheck(undefined);
  };
  const save = async () => {
    if (!draft.name.trim() || !draft.business.trim() || !draft.memberTier.trim()) throw new Error('客户名称、业务类型和会员等级不能只填空格');
    if (!current && !check) {
      setCheck(await directory.duplicates(draft.name, sensitive ? draft.duplicateCheckPhone : undefined,
        sensitive && draft.category === 'COMPANY' ? draft.businessCreditCode : undefined));
      return;
    }
    if (check?.items.length && (draft.duplicateOverrideReason?.trim().length ?? 0) < 4) throw new Error('请用至少 4 个字说明仍需建档的原因');
    saved(await directory.saveCustomer(draft, current, sensitive));
  };
  return <Editor title={current ? '编辑客户' : '新增客户'} close={close} save={save} submit={current ? '保存修改' : check ? '确认建档' : '核对重复客户'}>
    <div className="pd-directory-grid">
      <label>客户名称<input className="pd-input" required maxLength={200} value={draft.name} onChange={e => change('name', e.target.value)} /></label>
      <label>客户分类<select className="pd-select" value={draft.category} onChange={e => change('category', e.target.value)}>
        <option value="PERSON">个人</option><option value="COMPANY">企业</option></select></label>
      <label>业务类型<input className="pd-input" required maxLength={64} placeholder="如商城、票务" value={draft.business} onChange={e => change('business', e.target.value)} /></label>
      <label>会员等级<input className="pd-input" required maxLength={64} value={draft.memberTier} onChange={e => change('memberTier', e.target.value)} /></label>
      <label>会员到期日<input className="pd-input" type="date" value={draft.memberExpiresAt ?? ''} onChange={e => change('memberExpiresAt', e.target.value)} /></label>
      {!current && sensitive && <label>查重手机号<input className="pd-input" type="tel" pattern="1[3-9][0-9]{9}" maxLength={11} placeholder="仅用于核对重复客户" value={draft.duplicateCheckPhone ?? ''} onChange={e => change('duplicateCheckPhone', e.target.value)} /></label>}
      {sensitive && draft.category === 'COMPANY' && !isMasked(draft.businessCreditCode) && <label>统一社会信用代码<input className="pd-input" pattern="[0-9A-Z]{18}" maxLength={18} value={draft.businessCreditCode ?? ''} onChange={e => change('businessCreditCode', e.target.value.toUpperCase())} /></label>}
    </div>
    <label>备注<textarea className="pd-input" maxLength={1000} value={draft.remark ?? ''} onChange={e => change('remark', e.target.value)} /></label>
    {check && <div className="pd-notice" role="status">
      {check.partial && <p>查重接口暂不可用。仅展示名称关键词搜索的前 20 条，未核验电话和企业代码。</p>}
      {check.items.length ? <>请先确认以下客户是否重复
        <ul>{check.items.map((item, index) => <li key={index}>{item.name} · {item.reason}</li>)}</ul>
        <label>仍需建档的原因<input className="pd-input" required minLength={4} maxLength={200} value={draft.duplicateOverrideReason ?? ''} onChange={e => change('duplicateOverrideReason', e.target.value)} /></label>
      </> : '本次查询未发现相似客户，请确认建档。'}
    </div>}
  </Editor>;
}

export function Assignment({ current, type, close, saved }: EditProps & { current: Customer; type: LinkType | 'OWNER' }) {
  const owner = type === 'OWNER';
  const [selected, setSelected] = useState<Candidate[]>(() => {
    if (!owner) return [];
    const ids = current.ownerIds ?? (current.ownerId ? [current.ownerId] : []);
    return ids.map((id, i) => ({ id: String(id), label: current.ownerNames?.[i] ?? current.ownerName, detail: '' }));
  });
  const [note, setNote] = useState('');
  const title = owner ? '分配负责人' : type === 'MALL' ? '关联商城会员' : '关联演出年卡';
  const save = async () => {
    if (!selected.length) throw new Error('请选择候选项');
    saved(owner ? await directory.owners(current.id, selected.map(s => s.id), note, !!current.ownerIds)
      : await directory.link(current.id, type, selected[0].id));
  };
  return <Editor title={title + ' · ' + current.name} close={close} save={save} submit={'确认' + (owner ? '分配' : '关联')}>
    <p className="pd-hint">{owner ? '客户归公司所有。首位为主负责人，其余为协作负责人。' : '仅列出后端已核验属于该客户的候选项。'}</p>
    {selected.map((item, index) => <div key={item.id} className="pd-actions">
      <b>{owner ? index === 0 ? '主负责' : '协作' : '已选择'} · {item.label}（{item.id}）</b>
      {owner && index > 0 && <button type="button" className="pd-btn" onClick={() => setSelected([item, ...selected.filter(s => s.id !== item.id)])}>设为主负责</button>}
      <button className="pd-btn text" type="button" onClick={() => setSelected(selected.filter(s => s.id !== item.id))}>移除</button>
    </div>)}
    <Candidates load={(keyword, page) => directory.candidates(current.id, type, keyword, page)} selected={selected}
      choose={item => {
        if (!owner) setSelected([item]);
        else setSelected(selected.some(s => s.id === item.id) ? selected.filter(s => s.id !== item.id) : [...selected, item]);
      }} />
    {owner && <label>变更说明<input className="pd-input" maxLength={200} value={note} onChange={e => setNote(e.target.value)} /></label>}
  </Editor>;
}

export function Contacts({ id }: { id: string }) {
  const list = useAsync(() => directory.contacts(id), [id]);
  const [draft, setDraft] = useState<Contact>();
  const toast = useToast();
  const sensitive = canReadSensitive();
  return <>
    <div className="pd-card-head"><h3 className="pd-sub">客户联系人</h3>
      <button className="pd-btn" onClick={() => setDraft({ name: '', isPrimary: false, status: 'ACTIVE' })}>新增联系人</button></div>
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
