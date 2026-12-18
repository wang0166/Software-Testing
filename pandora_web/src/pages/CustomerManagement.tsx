import { useEffect, useRef, useState } from 'react';
import {
  crm, classifyCrmFailure, CANDIDATE_TYPES, CUSTOMER_CATEGORIES, FOLLOW_UP_DAYS, MEMBER_STATUSES,
  type Candidate, type Contact, type ContactInput, type Customer, type CustomerAuditEntry,
  type CustomerFilter, type CustomerInput, type DuplicateHit, type FollowUpReminder,
} from '../api/crm';
import { Empty, Modal, Skeleton, useToast } from '../components/ui';
import { useAsync } from '../hooks/hooks';
import { BenefitsPanel } from './Benefits';
import { CrmPages, CrmProblem, CrmState, errorMessage, formatCrmDate, formatCrmTime, formatFen } from './CrmView';

type CustomerTab = 'profiles' | 'reminders' | 'benefits';
const EMPTY_FILTER: CustomerFilter = {
  keyword: '', category: '', business: '', memberTier: '', ownerId: '', memberStatus: '', followedWithinDays: '', withoutFollowUp: false,
};

export function CustomerManagement() {
  const [tab, setTab] = useState<CustomerTab>('profiles');
  const [benefitCustomer, setBenefitCustomer] = useState<Customer | null>(null);
  const tabs: { key: CustomerTab; label: string }[] = [
    { key: 'profiles', label: '客户档案' }, { key: 'reminders', label: '跟进提醒' }, { key: 'benefits', label: '会员权益管理' },
  ];
  return <div className="pd-crm-page">
    <div className="pd-hero"><div><h2>客户管理</h2><p>维护客户档案、跟进计划和会员权益。</p></div></div>
    <div className="pd-crm-switch pd-crm-tabs" role="tablist" aria-label="客户管理页签">
      {tabs.map(item => <button key={item.key} type="button" role="tab" aria-selected={tab === item.key}
        className={'pd-btn' + (tab === item.key ? ' primary' : '')} onClick={() => setTab(item.key)}>{item.label}</button>)}
    </div>
    {tab === 'profiles' && <Profiles onOpenBenefits={customer => { setBenefitCustomer(customer); setTab('benefits'); }} />}
    {tab === 'reminders' && <Reminders />}
    {tab === 'benefits' && <BenefitsPanel customer={benefitCustomer} onPickCustomer={setBenefitCustomer} />}
  </div>;
}

function Profiles({ onOpenBenefits }: { onOpenBenefits: (customer: Customer) => void }) {
  const [draft, setDraft] = useState<CustomerFilter>(EMPTY_FILTER);
  const [applied, setApplied] = useState<CustomerFilter>(EMPTY_FILTER);
  const [page, setPage] = useState(1);
  const [creating, setCreating] = useState(false);
  const [selected, setSelected] = useState<Customer | null>(null);
  const owners = useAsync(() => crm.owners(), []);
  const list = useAsync(() => crm.customers(applied, page), [applied, page]);
  const ownerUnavailable = !owners.loading && !!owners.error;
  const pages = Math.max(1, Math.ceil((list.data?.total ?? 0) / 20));
  useEffect(() => { if (!list.loading && !list.error && page > pages) setPage(pages); }, [list.loading, list.error, page, pages]);

  const search = (next = draft) => {
    setPage(1);
    setApplied({ ...next, keyword: next.keyword?.trim() ?? '', business: next.business?.trim(), memberTier: next.memberTier?.trim() });
  };
  const field = (key: keyof typeof EMPTY_FILTER) => ({
    value: String(draft[key] ?? ''),
    onChange: (event: React.ChangeEvent<HTMLInputElement | HTMLSelectElement>) => setDraft({ ...draft, [key]: event.target.value } as CustomerFilter),
  });

  return <section className="pd-card">
    <div className="pd-card-head">
      <div><h3 className="pd-sub">客户档案</h3>{list.data && !list.error && <span className="pd-count">共 {list.data.total} 位客户</span>}</div>
      <button className="pd-btn primary" type="button" onClick={() => setCreating(true)}>+ 新建客户</button>
    </div>
    <form className="pd-crm-filters" onSubmit={event => { event.preventDefault(); search(); }}>
      <label>关键词<input className="pd-input" maxLength={80} placeholder="客户名称、编号或备注" {...field('keyword')} /></label>
      <label>客户分类<select className="pd-select" {...field('category')}>
        <option value="">全部分类</option>{Object.entries(CUSTOMER_CATEGORIES).map(([key, label]) => <option key={key} value={key}>{label}</option>)}
      </select></label>
      <label>业务类型<input className="pd-input" maxLength={64} placeholder="如商城、票务" {...field('business')} /></label>
      <label>会员等级<input className="pd-input" maxLength={64} placeholder="如金卡会员" {...field('memberTier')} /></label>
      <label>负责人<select className="pd-select" disabled={ownerUnavailable || owners.loading} {...field('ownerId')}>
        <option value="">全部负责人</option>
        {(owners.data ?? []).map(owner => <option key={owner.id} value={owner.id}>{owner.label}</option>)}
      </select></label>
      <label>会员状态<select className="pd-select" {...field('memberStatus')}>
        <option value="">全部状态</option>{Object.entries(MEMBER_STATUSES).map(([key, label]) => <option key={key} value={key}>{label}</option>)}
      </select></label>
      <label>最近跟进<select className="pd-select" {...field('followedWithinDays')}>
        <option value="">全部时间</option>{FOLLOW_UP_DAYS.map(days => <option key={days} value={days}>{days} 天内</option>)}
      </select></label>
      <label className="pd-crm-check"><input type="checkbox" checked={!!draft.withoutFollowUp}
        onChange={event => setDraft({ ...draft, withoutFollowUp: event.target.checked })} />仅看未跟进</label>
      <div className="pd-actions"><button className="pd-btn primary" type="submit">查询</button>
        <button className="pd-btn" type="button" onClick={() => { setDraft(EMPTY_FILTER); search(EMPTY_FILTER); }}>重置</button>
      </div>
    </form>
    {ownerUnavailable && <p className="pd-hint">负责人筛选暂不可用（{classifyCrmFailure(owners.error) === 'permission' ? '无权限' : '接口未部署'}），当前按全部负责人查询。</p>}
    {list.loading ? <Skeleton rows={4} />
      : list.error ? <CrmState context="客户列表" error={list.error} retry={list.reload} />
      : list.data?.items.length ? <>
        <div className="pd-scroll-x"><table className="pd-table pd-crm-table">
          <thead><tr><th scope="col">客户</th><th scope="col">分类 / 业务</th><th scope="col">会员</th><th scope="col">负责人</th><th scope="col">最近跟进</th><th scope="col">操作</th></tr></thead>
          <tbody>{list.data.items.map(row => <tr key={row.id}>
            <td><div className="pd-member-copy"><b>{row.name}</b><small>{row.maskedContact ?? '联系方式未提供'} · 编号 {row.id}</small></div></td>
            <td><div className="pd-member-copy"><b>{CUSTOMER_CATEGORIES[row.category]}</b><small>{row.business}</small></div></td>
            <td><div className="pd-member-copy"><b>{row.memberTier || '—'}</b><small>{row.memberStatus ? MEMBER_STATUSES[row.memberStatus] : '会员状态未提供'}</small></div></td>
            <td><div className="pd-member-copy"><b>{row.ownerName ?? '未分配'}</b><small>{row.ownerIds.length > 1 ? '协作 ' + (row.ownerIds.length - 1) + ' 人' : '主负责人'}</small></div></td>
            <td>{row.lastFollowUpAt ? formatCrmTime(row.lastFollowUpAt) : '未跟进'}</td>
            <td><button className="pd-btn text" type="button" onClick={() => setSelected(row)}>查看详情</button></td>
          </tr>)}</tbody>
        </table></div>
        <CrmPages page={page} total={list.data.total} onPage={setPage} />
      </> : <Empty title="没有符合条件的客户" hint="可调整筛选条件，或新建一位客户。" />}
    {creating && <CustomerForm onClose={() => setCreating(false)} onSaved={() => { setCreating(false); list.reload(); }} />}
    {selected && <CustomerDetail customer={selected} onClose={() => setSelected(null)}
      onChanged={updated => { setSelected(updated); list.reload(); }}
      onOpenBenefits={customer => { setSelected(null); onOpenBenefits(customer); }} />}
  </section>;
}

function CustomerForm({ customer, onClose, onSaved }: { customer?: Customer; onClose: () => void; onSaved: (saved: Customer) => void }) {
  const [form, setForm] = useState<CustomerInput>({
    name: customer?.name ?? '', category: customer?.category ?? 'PERSON', business: customer?.business ?? '',
    memberTier: customer?.memberTier ?? '', memberExpiresAt: customer?.memberExpiresAt?.slice(0, 10) ?? '',
    businessCreditCode: customer?.businessCreditCode ?? '', remark: customer?.remark ?? '',
    duplicateCheckPhone: '', duplicateOverrideReason: '',
  });
  const [hits, setHits] = useState<DuplicateHit[] | null>(null);
  const [checkNote, setCheckNote] = useState('');
  const [error, setError] = useState('');
  const [saving, setSaving] = useState(false);
  const pending = useRef(false);
  const field = (key: keyof CustomerInput) => ({
    value: String(form[key] ?? ''),
    onChange: (event: React.ChangeEvent<HTMLInputElement | HTMLSelectElement | HTMLTextAreaElement>) => {
      if (['name', 'duplicateCheckPhone', 'businessCreditCode'].includes(key)) setHits(null);
      setForm({ ...form, [key]: event.target.value } as CustomerInput); setError('');
    },
  });

  const duplicateCheck = async (): Promise<DuplicateHit[]> => {
    try {
      return await crm.duplicateCheck(form.name, form.duplicateCheckPhone ?? '', form.businessCreditCode);
    } catch (failure) {
      if (classifyCrmFailure(failure) !== 'missing') throw failure;
      // 查重接口未部署时只按名称提示，不能据此认定电话和信用代码唯一。
      const fallback = await crm.customers({ keyword: form.name.trim() }, 1);
      setCheckNote('查重接口尚未部署，此处仅按名称关键词匹配前 ' + Math.min(20, fallback.items.length) + ' 条，不能认定电话和企业代码唯一。');
      return fallback.items.map(item => ({ customer: { id: item.id, name: item.name }, matchedFields: ['name'], reason: '名称关键词匹配' }));
    }
  };

  const submit = async () => {
    if (pending.current) return;
    pending.current = true;
    setSaving(true);
    setError('');
    try {
      let current = hits;
      if (!customer && current === null) {
        current = await duplicateCheck();
        setHits(current);
        if (current.length && !form.duplicateOverrideReason?.trim()) {
          setError('发现疑似重复客户，请核对下方列表；确认不是同一客户时填写覆盖理由（4–200 字）后再提交。');
          return;
        }
      }
      if (!customer && current?.length && !form.duplicateOverrideReason?.trim()) {
        setError('请填写覆盖查重的理由（4–200 字）');
        return;
      }
      onSaved(await crm.saveCustomer(customer?.id ?? null, form));
    } catch (failure) { setError(errorMessage(failure)); }
    finally { pending.current = false; setSaving(false); }
  };

  return <Modal title={customer ? '编辑客户档案' : '新建客户'} onClose={() => !saving && onClose()} footer={<div className="pd-actions">
    <button className="pd-btn" type="button" disabled={saving} onClick={onClose}>取消</button>
    <button className="pd-btn primary" type="button" disabled={saving} onClick={submit}>{saving ? '保存中…' : customer ? '保存修改' : '查重并建档'}</button>
  </div>}>
    <form className="pd-form" noValidate onSubmit={event => { event.preventDefault(); submit(); }}>
      <label>客户名称<input className="pd-input" maxLength={200} required {...field('name')} /></label>
      <label>客户分类<select className="pd-select" {...field('category')}>
        {Object.entries(CUSTOMER_CATEGORIES).map(([key, label]) => <option key={key} value={key}>{label}</option>)}
      </select></label>
      <label>业务类型<input className="pd-input" maxLength={64} required placeholder="如商城、票务" {...field('business')} /></label>
      <label>会员等级<input className="pd-input" maxLength={64} {...field('memberTier')} /></label>
      <label>会员到期日<input className="pd-input" type="date" {...field('memberExpiresAt')} /></label>
      <label>统一社会信用代码<input className="pd-input" maxLength={64} {...field('businessCreditCode')} /></label>
      <label>备注<textarea className="pd-input" maxLength={1000} rows={3} {...field('remark')} /></label>
      {!customer && <>
        <label>查重手机号<input className="pd-input" maxLength={20} placeholder="选填，仅用于查重，不写入档案" {...field('duplicateCheckPhone')} /></label>
        {hits && hits.length > 0 && <div className="pd-crm-duplicates">
          <h4 className="pd-sub">疑似重复客户</h4>
          <ul className="pd-crm-history">{hits.map((hit, index) => <li key={index}>
            <strong>{hit.customer ? hit.customer.name : '受限匹配'}</strong>
            <small>{hit.matchedFields.length ? '命中：' + hit.matchedFields.join('、') : ''}{hit.reason ? ' · ' + hit.reason : ''}</small>
            {hit.customer && <small>编号 {hit.customer.id}</small>}
          </li>)}</ul>
          <label>覆盖查重理由<textarea className="pd-input" maxLength={200} rows={2} required {...field('duplicateOverrideReason')} /></label>
        </div>}
      </>}
      {checkNote && <p className="pd-hint">{checkNote}</p>}
      {error && <CrmProblem message={error} />}
    </form>
  </Modal>;
}

type DetailTab = 'profile' | 'contacts' | 'owners' | 'orders' | 'benefits' | 'followUps' | 'audit';
const DETAIL_TABS: { key: DetailTab; label: string }[] = [
  { key: 'profile', label: '档案' }, { key: 'contacts', label: '联系人' }, { key: 'owners', label: '负责人' },
  { key: 'orders', label: '订单' }, { key: 'benefits', label: '权益' }, { key: 'followUps', label: '跟进' }, { key: 'audit', label: '审计' },
];

function CustomerDetail({ customer, onClose, onChanged, onOpenBenefits }: {
  customer: Customer; onClose: () => void; onChanged: (updated: Customer) => void; onOpenBenefits: (customer: Customer) => void;
}) {
  const [tab, setTab] = useState<DetailTab>('profile');
  const [editing, setEditing] = useState(false);
  return <Modal title={'客户详情 · ' + customer.name} onClose={onClose}>
    <div className="pd-crm-switch pd-crm-tabs" role="tablist" aria-label="客户详情页签">
      {DETAIL_TABS.map(item => <button key={item.key} type="button" role="tab" aria-selected={tab === item.key}
        className={'pd-btn' + (tab === item.key ? ' primary' : '')} onClick={() => setTab(item.key)}>{item.label}</button>)}
    </div>
    {tab === 'profile' && <CustomerProfile customer={customer} onEdit={() => setEditing(true)} onOpenBenefits={onOpenBenefits} />}
    {tab === 'contacts' && <ContactsPanel customerId={customer.id} />}
    {tab === 'owners' && <OwnersPanel customer={customer} onChanged={onChanged} />}
    {tab === 'orders' && <OrdersPanel customerId={customer.id} />}
    {tab === 'benefits' && <BenefitsPanel customer={customer} />}
    {tab === 'followUps' && <FollowUpsPanel customerId={customer.id} />}
    {tab === 'audit' && <CustomerAuditPanel customerId={customer.id} />}
    {editing && <CustomerForm customer={customer} onClose={() => setEditing(false)} onSaved={saved => { setEditing(false); onChanged(saved); }} />}
  </Modal>;
}

function CustomerProfile({ customer, onEdit, onOpenBenefits }: { customer: Customer; onEdit: () => void; onOpenBenefits: (customer: Customer) => void }) {
  const ticket = useAsync(() => crm.ticketPass(customer.id), [customer.id]);
  return <>
    <dl className="pd-record-details">
      <div><dt>客户编号</dt><dd>{customer.id}</dd></div>
      <div><dt>分类 / 业务</dt><dd>{CUSTOMER_CATEGORIES[customer.category]} · {customer.business}</dd></div>
      <div><dt>会员等级</dt><dd>{customer.memberTier || '—'}</dd></div>
      <div><dt>会员状态</dt><dd>{customer.memberStatus ? MEMBER_STATUSES[customer.memberStatus] : '未提供'}</dd></div>
      <div><dt>会员到期</dt><dd>{formatCrmDate(customer.memberExpiresAt)}</dd></div>
      <div><dt>联系方式</dt><dd>{customer.maskedContact ?? '未授权查看'}</dd></div>
      <div><dt>信用代码</dt><dd>{customer.businessCreditCode ?? '未提供'}</dd></div>
      <div><dt>负责人</dt><dd>{customer.ownerNames.length ? customer.ownerNames.join('、') : customer.ownerName ?? '未分配'}</dd></div>
      <div><dt>最近跟进</dt><dd>{customer.lastFollowUpAt ? formatCrmTime(customer.lastFollowUpAt) : '未跟进'}</dd></div>
      <div><dt>商城会员关联</dt><dd>{customer.linkedMallMemberId ?? '未关联'}</dd></div>
      <div><dt>年卡关联</dt><dd>{customer.linkedTicketCardId ?? '未关联'}</dd></div>
      <div><dt>备注</dt><dd>{customer.remark || '—'}</dd></div>
    </dl>
    <div className="pd-actions pd-crm-detail-actions">
      <button className="pd-btn" type="button" onClick={onEdit}>编辑档案</button>
      <button className="pd-btn" type="button" onClick={() => onOpenBenefits(customer)}>查看会员权益</button>
    </div>
    <section className="pd-crm-detail-section"><h3 className="pd-sub">年卡额度</h3>
      {ticket.loading ? <Skeleton rows={2} /> : ticket.error ? <CrmState context="年卡" error={ticket.error} retry={ticket.reload} />
        : ticket.data ? <>
          <dl className="pd-crm-metrics">
            <div><dt>等级</dt><dd>{ticket.data.tier || '—'}</dd></div>
            <div><dt>已用</dt><dd>{ticket.data.usedCount} / {ticket.data.totalCount}</dd></div>
            <div><dt>剩余</dt><dd>{ticket.data.remainingCount}</dd></div>
          </dl>
          {ticket.data.history.length ? <ul className="pd-crm-history">{ticket.data.history.map(item => <li key={item.id}>
            <strong>{item.eventName}</strong><small>{formatCrmTime(item.usedAt)}</small></li>)}</ul>
            : <p className="pd-hint">暂无年卡使用记录。</p>}
        </> : <p className="pd-hint">未关联年卡。</p>}
    </section>
  </>;
}

function ContactsPanel({ customerId }: { customerId: string }) {
  const list = useAsync(() => crm.contacts(customerId), [customerId]);
  const [editing, setEditing] = useState<Contact | 'new' | null>(null);
  return <>
    <div className="pd-card-head pd-crm-detail-head"><h3 className="pd-sub">联系人</h3>
      <button className="pd-btn" type="button" onClick={() => setEditing('new')}>+ 新增联系人</button>
    </div>
    {list.loading ? <Skeleton rows={3} /> : list.error ? <CrmState context="联系人" error={list.error} retry={list.reload} />
      : list.data?.items.length ? <div className="pd-scroll-x"><table className="pd-table pd-crm-table">
        <thead><tr><th scope="col">姓名 / 职务</th><th scope="col">联系方式</th><th scope="col">状态</th><th scope="col">操作</th></tr></thead>
        <tbody>{list.data.items.map(item => <tr key={item.id}>
          <td><div className="pd-member-copy"><b>{item.name}{item.isPrimary && ' · 主要'}</b><small>{item.position || '未填写职务'}</small></div></td>
          <td><div className="pd-member-copy"><b>{item.phone ?? '未授权'}</b><small>{item.email ?? '未授权'}</small></div></td>
          <td>{item.status === 'ACTIVE' ? '有效' : '已停用'}</td>
          <td><button className="pd-btn text" type="button" onClick={() => setEditing(item)}>编辑</button></td>
        </tr>)}</tbody>
      </table></div> : <Empty title="暂无联系人" />}
    {editing && <ContactForm customerId={customerId} contact={editing === 'new' ? undefined : editing}
      onClose={() => setEditing(null)} onSaved={() => { setEditing(null); list.reload(); }} />}
  </>;
}

function ContactForm({ customerId, contact, onClose, onSaved }: { customerId: string; contact?: Contact; onClose: () => void; onSaved: () => void }) {
  const [form, setForm] = useState<ContactInput>({
    name: contact?.name ?? '', position: contact?.position ?? '', phone: contact?.phone ?? '',
    email: contact?.email ?? '', note: contact?.note ?? '', isPrimary: contact?.isPrimary ?? false,
    status: contact?.status ?? 'ACTIVE',
  });
  const [error, setError] = useState('');
  const [saving, setSaving] = useState(false);
  const pending = useRef(false);
  const save = async () => {
    if (pending.current) return;
    pending.current = true;
    setSaving(true);
    setError('');
    try { await crm.saveContact(customerId, contact?.id ?? null, form); onSaved(); }
    catch (failure) { setError(errorMessage(failure)); }
    finally { pending.current = false; setSaving(false); }
  };
  const text = (key: keyof ContactInput) => ({
    value: String(form[key] ?? ''),
    onChange: (event: React.ChangeEvent<HTMLInputElement | HTMLTextAreaElement>) => setForm({ ...form, [key]: event.target.value } as ContactInput),
  });
  return <Modal title={contact ? '编辑联系人' : '新增联系人'} onClose={() => !saving && onClose()} footer={<div className="pd-actions">
    <button className="pd-btn" type="button" disabled={saving} onClick={onClose}>取消</button>
    <button className="pd-btn primary" type="button" disabled={saving} onClick={save}>{saving ? '保存中…' : '保存联系人'}</button>
  </div>}>
    <form className="pd-form" noValidate onSubmit={event => { event.preventDefault(); save(); }}>
      <label>姓名<input className="pd-input" maxLength={64} required {...text('name')} /></label>
      <label>职务<input className="pd-input" maxLength={64} {...text('position')} /></label>
      <label>电话<input className="pd-input" maxLength={20} placeholder="留空并保存可保留原值" {...text('phone')} /></label>
      <label>邮箱<input className="pd-input" maxLength={120} placeholder="留空并保存可保留原值" {...text('email')} /></label>
      <label>备注<textarea className="pd-input" maxLength={500} rows={2} {...text('note')} /></label>
      <label>状态<select className="pd-select" value={form.status} onChange={event => setForm({ ...form, status: event.target.value as ContactInput['status'] })}>
        <option value="ACTIVE">有效</option><option value="INACTIVE">已停用</option>
      </select></label>
      <label className="pd-crm-check"><input type="checkbox" checked={form.isPrimary} onChange={event => setForm({ ...form, isPrimary: event.target.checked })} />设为主要联系人</label>
      {error && <CrmProblem message={error} />}
    </form>
  </Modal>;
}

function OwnersPanel({ customer, onChanged }: { customer: Customer; onChanged: (updated: Customer) => void }) {
  const [page, setPage] = useState(1);
  const [keyword, setKeyword] = useState('');
  const [applied, setApplied] = useState('');
  const [picked, setPicked] = useState<string[]>(customer.ownerIds.length ? customer.ownerIds : customer.ownerId ? [customer.ownerId] : []);
  const [note, setNote] = useState('');
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState('');
  const pending = useRef(false);
  const candidates = useAsync(() => crm.candidates(customer.id, 'OWNER', applied, page), [customer.id, applied, page]);
  const toast = useToast();
  const toggle = (id: string) => {
    setPicked(current => current.includes(id) ? current.filter(value => value !== id) : [...current, id]);
  };
  const save = async () => {
    if (pending.current || !picked.length) return;
    pending.current = true;
    setSaving(true);
    setError('');
    try {
      const saved = await crm.assignOwners(customer.id, picked, note);
      toast.push('ok', '负责人已保存');
      onChanged({ ...customer, ownerIds: saved.ownerIds, ownerNames: saved.ownerNames, ownerId: saved.ownerIds[0] ?? null, ownerName: saved.ownerNames[0] ?? null });
    } catch (failure) { setError(errorMessage(failure)); }
    finally { pending.current = false; setSaving(false); }
  };
  return <>
    <p className="pd-hint">首位为客服主责，其余为协作员工。整组保存，失败不会部分生效。</p>
    <form className="pd-crm-filters" onSubmit={event => { event.preventDefault(); setPage(1); setApplied(keyword.trim()); }}>
      <label>搜索可分配员工<input className="pd-input" maxLength={80} value={keyword} onChange={event => setKeyword(event.target.value)} /></label>
      <button className="pd-btn" type="submit">查询</button>
    </form>
    {candidates.loading ? <Skeleton rows={3} /> : candidates.error ? <CrmState context="负责人候选" error={candidates.error} retry={candidates.reload} />
      : candidates.data?.items.length ? <>
        <fieldset className="pd-form-section pd-crm-candidates" disabled={saving}><legend>选择负责人（按点击顺序保存）</legend>
          {candidates.data.items.map((candidate: Candidate) => <label key={candidate.id}>
            <input type="checkbox" checked={picked.includes(candidate.id)} onChange={() => toggle(candidate.id)} />
            <span>{candidate.label}<small>{candidate.detail || CANDIDATE_TYPES.OWNER}</small></span>
          </label>)}
        </fieldset>
        <CrmPages page={page} total={candidates.data.total} onPage={setPage} />
      </> : <Empty title="没有可分配的员工" hint="仅列出在职且可分配的员工。" />}
    <div className="pd-crm-detail-section pd-form">
      <label>分工说明（选填）<textarea className="pd-input" maxLength={200} rows={2} value={note} onChange={event => setNote(event.target.value)} /></label>
      <p className="pd-hint">当前顺序：{picked.length ? picked.join(' → ') : '未选择'}</p>
      <div className="pd-actions"><button className="pd-btn primary" type="button" disabled={saving || !picked.length} onClick={save}>{saving ? '保存中…' : '保存负责人'}</button></div>
      {error && <CrmProblem message={error} />}
    </div>
  </>;
}

function OrdersPanel({ customerId }: { customerId: string }) {
  const [page, setPage] = useState(1);
  const list = useAsync(() => crm.customerOrders(customerId, page), [customerId, page]);
  if (list.loading) return <Skeleton rows={3} />;
  if (list.error) return <CrmState context="客户订单" error={list.error} retry={list.reload} />;
  if (!list.data?.items.length) return <Empty title="暂无商城订单" />;
  return <>
    <div className="pd-scroll-x"><table className="pd-table pd-crm-table">
      <thead><tr><th scope="col">订单</th><th scope="col">金额 / 实付</th><th scope="col">状态</th><th scope="col">下单时间</th></tr></thead>
      <tbody>{list.data.items.map(order => <tr key={order.id}>
        <td><div className="pd-member-copy"><b>{order.orderNumber}</b><small>{order.productSummary || '未提供商品信息'}</small></div></td>
        <td><div className="pd-member-copy"><b>{formatFen(order.amountFen)}</b><small>{order.paidAmountFen === null ? '实付未提供' : '实付 ' + formatFen(order.paidAmountFen)}</small></div></td>
        <td><div className="pd-member-copy"><b>{order.status || '—'}</b><small>{order.paymentStatus || '支付状态未提供'}</small></div></td>
        <td>{formatCrmTime(order.orderedAt)}</td>
      </tr>)}</tbody>
    </table></div>
    <CrmPages page={page} total={list.data.total} onPage={setPage} />
  </>;
}

function FollowUpsPanel({ customerId }: { customerId: string }) {
  const [page, setPage] = useState(1);
  const [adding, setAdding] = useState(false);
  const list = useAsync(async () => {
    try {
      const result = await crm.followUps(customerId, '', page);
      return { items: result.items, total: result.total, fallback: false };
    } catch (failure) {
      if (classifyCrmFailure(failure) !== 'missing') throw failure;
      // 跟进接口未部署时，从该客户已有业务记录中筛出跟进，不伪造数据。
      const activities = await crm.activities(customerId);
      const items = activities.filter(item => item.kind === 'FOLLOW_UP');
      return { items, total: items.length, fallback: true };
    }
  }, [customerId, page]);
  return <>
    <div className="pd-card-head pd-crm-detail-head"><h3 className="pd-sub">跟进记录</h3>
      <button className="pd-btn" type="button" onClick={() => setAdding(true)}>+ 新增跟进</button></div>
    {list.loading ? <Skeleton rows={3} /> : list.error ? <CrmState context="跟进记录" error={list.error} retry={list.reload} />
      : <>
        {list.data?.fallback && <p className="pd-hint">跟进列表接口尚未部署，以下为该客户业务记录中的跟进项，可能不完整。</p>}
        {list.data?.items.length ? <ul className="pd-crm-history">{list.data.items.map(item => <li key={item.id}>
          <strong>{item.title}</strong>
          <small>{formatCrmTime(item.date)} · {item.ownerName || '未记录负责人'} · {item.status || '状态未提供'}</small>
          {item.note && <p>{item.note}</p>}
          {item.nextPlan && <p>下次计划：{item.nextPlan}{item.nextFollowUpDate ? '（' + item.nextFollowUpDate + '）' : ''}</p>}
        </li>)}</ul> : <Empty title="暂无跟进记录" />}
        {!list.data?.fallback && list.data && <CrmPages page={page} total={list.data.total} onPage={setPage} />}
      </>}
    {adding && <FollowUpForm customerId={customerId} onClose={() => setAdding(false)} onSaved={() => { setAdding(false); list.reload(); }} />}
  </>;
}

function FollowUpForm({ customerId, onClose, onSaved }: { customerId: string; onClose: () => void; onSaved: () => void }) {
  const today = new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Shanghai' }).format(new Date());
  const [form, setForm] = useState({ title: '', date: today, note: '', nextPlan: '', nextFollowUpDate: '' });
  const [error, setError] = useState('');
  const [saving, setSaving] = useState(false);
  const pending = useRef(false);
  const save = async () => {
    if (pending.current) return;
    pending.current = true;
    setSaving(true);
    setError('');
    try { await crm.createFollowUp(customerId, form); onSaved(); }
    catch (failure) { setError(errorMessage(failure)); }
    finally { pending.current = false; setSaving(false); }
  };
  return <Modal title="新增跟进" onClose={() => !saving && onClose()} footer={<div className="pd-actions">
    <button className="pd-btn" type="button" disabled={saving} onClick={onClose}>取消</button>
    <button className="pd-btn primary" type="button" disabled={saving} onClick={save}>{saving ? '保存中…' : '保存跟进'}</button>
  </div>}>
    <form className="pd-form" noValidate onSubmit={event => { event.preventDefault(); save(); }}>
      <label>跟进事项<input className="pd-input" maxLength={200} required value={form.title} onChange={event => setForm({ ...form, title: event.target.value })} /></label>
      <label>跟进日期<input className="pd-input" type="date" required value={form.date} onChange={event => setForm({ ...form, date: event.target.value })} /></label>
      <label>沟通内容<textarea className="pd-input" maxLength={2000} rows={3} value={form.note} onChange={event => setForm({ ...form, note: event.target.value })} /></label>
      <label>下次计划<textarea className="pd-input" maxLength={500} rows={2} value={form.nextPlan} onChange={event => setForm({ ...form, nextPlan: event.target.value })} /></label>
      <label>下次跟进日期<input className="pd-input" type="date" value={form.nextFollowUpDate} onChange={event => setForm({ ...form, nextFollowUpDate: event.target.value })} /></label>
      {error && <CrmProblem message={error} />}
    </form>
  </Modal>;
}

function CustomerAuditPanel({ customerId }: { customerId: string }) {
  const [group, setGroup] = useState<'OWNER' | ''>('');
  const [page, setPage] = useState(1);
  const list = useAsync(() => crm.customerAudit(customerId, group, page), [customerId, group, page]);
  return <>
    <div className="pd-crm-switch" role="group" aria-label="客户操作筛选">
      <button type="button" className={'pd-btn' + (group === '' ? ' primary' : '')} aria-pressed={group === ''} onClick={() => { setGroup(''); setPage(1); }}>全部变更</button>
      <button type="button" className={'pd-btn' + (group === 'OWNER' ? ' primary' : '')} aria-pressed={group === 'OWNER'} onClick={() => { setGroup('OWNER'); setPage(1); }}>负责人变更</button>
    </div>
    {list.loading ? <Skeleton rows={3} /> : list.error ? <CrmState context="客户操作记录" error={list.error} retry={list.reload} />
      : list.data?.items.length ? <>
        <AuditList entries={list.data.items} />
        <CrmPages page={page} total={list.data.total} onPage={setPage} />
      </> : <Empty title="暂无操作记录" />}
  </>;
}

function AuditList({ entries }: { entries: CustomerAuditEntry[] }) {
  return <div className="pd-scroll-x"><table className="pd-table pd-crm-table">
    <thead><tr><th scope="col">动作 / 时间</th><th scope="col">操作人</th><th scope="col">摘要</th><th scope="col">字段变化</th></tr></thead>
    <tbody>{entries.map(entry => <tr key={entry.id}>
      <td><div className="pd-member-copy"><b>{entry.action}</b><small>{formatCrmTime(entry.createdAt)}</small></div></td>
      <td><div className="pd-member-copy"><b>{entry.operatorName}</b><small>{entry.source}</small></div></td>
      <td>{entry.summary || '未提供摘要'}</td>
      <td>{entry.changes.length ? <ul className="pd-crm-changes">{entry.changes.map((change, index) =>
        <li key={index}>{change.field}：{change.before ?? '—'} → {change.after ?? '—'}</li>)}</ul> : <span className="pd-hint">未提供变更明细</span>}</td>
    </tr>)}</tbody>
  </table></div>;
}

function Reminders() {
  const [days, setDays] = useState<number>(30);
  const list = useAsync(() => crm.reminders(days), [days]);
  return <section className="pd-card">
    <div className="pd-card-head"><div><h3 className="pd-sub">跟进提醒</h3>
      <p className="pd-hint">按下次跟进日期列出待处理客户，已完成和已取消的不会出现。</p></div>
      <label className="pd-crm-inline-field">提醒范围
        <select className="pd-select" value={days} onChange={event => setDays(Number(event.target.value))}>
          {FOLLOW_UP_DAYS.map(value => <option key={value} value={value}>{value} 天内</option>)}
        </select>
      </label>
    </div>
    {list.loading ? <Skeleton rows={3} /> : list.error ? <CrmState context="跟进提醒" error={list.error} retry={list.reload} />
      : list.data?.length ? <div className="pd-scroll-x"><table className="pd-table pd-crm-table">
        <thead><tr><th scope="col">到期日</th><th scope="col">客户</th><th scope="col">跟进事项</th><th scope="col">负责人</th><th scope="col">下次计划</th></tr></thead>
        <tbody>{list.data.map((item: FollowUpReminder) => <tr key={item.activityId}>
          <td>{formatCrmDate(item.dueDate)}</td>
          <td><div className="pd-member-copy"><b>{item.customerName}</b><small>编号 {item.customerId}</small></div></td>
          <td><div className="pd-member-copy"><b>{item.title}</b><small>{item.status || '状态未提供'}</small></div></td>
          <td>{item.ownerName || '—'}</td>
          <td>{item.nextPlan || '—'}</td>
        </tr>)}</tbody>
      </table></div> : <Empty title="没有到期的跟进提醒" hint="调整提醒范围，或先为客户新增跟进计划。" />}
  </section>;
}
