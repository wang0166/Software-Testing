import { useState } from 'react';
import { chinaDate, directory } from '../api/directory';
import { Editor } from './DirectoryView';

export function FollowUpForm({ id, close, saved }: { id: string; close: () => void; saved: () => void }) {
  const [form, setForm] = useState(() => ({ title: '', date: chinaDate(new Date()), note: '', nextPlan: '', nextFollowUpDate: '' }));
  return <Editor title="新增跟进" close={close} submit="保存跟进" save={async () => {
    await directory.createFollowUp(id, form);
    saved();
  }}>
    <label>跟进事项<input className="pd-input" maxLength={200} required value={form.title} onChange={event => setForm({ ...form, title: event.target.value })} /></label>
    <label>跟进日期<input className="pd-input" type="date" required value={form.date} onChange={event => setForm({ ...form, date: event.target.value })} /></label>
    <label>沟通内容<textarea className="pd-input" maxLength={2000} rows={3} value={form.note} onChange={event => setForm({ ...form, note: event.target.value })} /></label>
    <label>下次计划<textarea className="pd-input" maxLength={500} rows={2} value={form.nextPlan} onChange={event => setForm({ ...form, nextPlan: event.target.value })} /></label>
    <label>下次跟进日期<input className="pd-input" type="date" value={form.nextFollowUpDate} onChange={event => setForm({ ...form, nextFollowUpDate: event.target.value })} /></label>
  </Editor>;
}
