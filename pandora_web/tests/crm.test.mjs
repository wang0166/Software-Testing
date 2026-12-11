import { test, beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { build } from 'esbuild';
import { resolve } from 'node:path';

await build({ stdin: { contents: "export * from './src/api/crm'; export { setTokens } from './src/api/http';", resolveDir: process.cwd() },
  bundle: true, platform: 'node', format: 'esm', outfile: resolve('dist/tests/crm-bundle.mjs'),
  define: { 'import.meta.env': '{"DEV":false,"VITE_API_BASE":"/api"}' } });
const { crm, setTokens } = await import('../dist/tests/crm-bundle.mjs');
const memory = new Map();
globalThis.localStorage = { getItem: key => memory.get(key) ?? null, setItem(key, value) { memory.set(key, value); }, removeItem(key) { memory.delete(key); } };
globalThis.window = new EventTarget();
beforeEach(() => { memory.clear(); globalThis.fetch = async () => { throw new Error('测试不能联网'); }; });

const reply = (data, status = 200) => new Response(JSON.stringify({ data, code: status === 200 ? 0 : status, message: status === 409 ? '状态已变化' : 'ok' }), { status });
const service = { id: 42, customerName: '客户甲', submitterName: '业务员', status: 'PENDING', submittedAt: '2026-12-11T10:00:00+08:00', type: 'BENEFIT_CONFIG', title: '补发权益', amountFen: null, orderNumber: null };
const preview = { id: 'batch-a', fileName: '模板.xlsx', status: 'PREVIEW', version: 1, total: 4, ready: 1, duplicate: 1, invalid: 1, unmatched: 1, imported: 0 };

test('审批查询按真实状态和类型，拒绝筛选不符的返回', async () => {
  let items = [service];
  globalThis.fetch = async path => {
    const url = new URL(path, 'http://fixture');
    assert.equal(url.pathname, '/api/crm/service-requests');
    assert.equal(url.searchParams.get('status'), 'PENDING');
    assert.equal(url.searchParams.get('type'), 'BENEFIT_CONFIG');
    return reply({ page: 1, size: 20, total: items.length, items });
  };
  const filter = { status: 'PENDING', type: 'BENEFIT_CONFIG', page: 1 };
  assert.equal((await crm.reviewList('service', filter)).items[0].id, '42');
  items = [{ ...service, status: 'APPROVED' }];
  await assert.rejects(crm.reviewList('service', filter), /筛选/);
});

test('驳回填写理由，审批结果须属于同一记录、状态和更新后的版本', async () => {
  let calls = 0, result = { id: 42, status: 'REJECTED', version: 4 };
  globalThis.fetch = async (path, options) => {
    assert.equal(path, '/api/crm/service-requests/42/review');
    assert.equal(options.method, 'POST');
    assert.deepEqual(JSON.parse(options.body), { decision: 'REJECT', reason: '凭证有误', version: 3 });
    calls++;
    return reply(result);
  };
  await assert.rejects(crm.review('service', '42', 3, 'REJECT', '  '), /驳回理由/);
  assert.equal(calls, 0);
  await crm.review('service', '42', 3, 'REJECT', ' 凭证有误 ');
  result = { id: 43, status: 'REJECTED', version: 4 };
  await assert.rejects(crm.review('service', '42', 3, 'REJECT', '凭证有误'), /审批结果/);
});

test('财务保留金额分和真实零值，缺失或错月份不当作零营收', async () => {
  const report = { month: '2026-12', totalAmountFen: 0, orderCount: 0, byBusinessFen: {} };
  let result = report;
  globalThis.fetch = async path => { assert.equal(path, '/api/crm/revenue/summary?month=2026-12'); return reply(result); };
  assert.deepEqual(await crm.revenue('2026-12'), report);
  result = { ...report, totalAmountFen: null };
  await assert.rejects(crm.revenue('2026-12'), /营收/);
  result = { ...report, month: '2026-11' };
  await assert.rejects(crm.revenue('2026-12'), /营收/);
});

test('业务接口尚未部署或拒绝访问，页面客户端保留真实失败', async () => {
  globalThis.fetch = async () => reply(null, 404);
  await assert.rejects(crm.reviewList('order', { page: 1 }), /接口尚未部署/);
  globalThis.fetch = async () => reply(null, 403);
  await assert.rejects(crm.revenue('2026-12'), error => error.httpStatus === 403);
});

test('Excel 按 multipart 上传且保留鉴权，提交只认同一批次的服务端回执', async () => {
  setTokens('test-token');
  const file = new File(['fixture'], '模板.xlsx');
  let result = preview;
  globalThis.fetch = async (path, options) => {
    assert.equal(options.headers.Authorization, 'Bearer test-token');
    if (path === '/api/crm/mall-imports') {
      assert.equal(options.headers['Content-Type'], undefined);
      assert.equal(options.body.get('file').name, '模板.xlsx');
    } else {
      assert.equal(path, '/api/crm/mall-imports/batch-a/commit');
      assert.deepEqual(JSON.parse(options.body), { version: 1 });
    }
    return reply(result);
  };
  assert.deepEqual(await crm.previewImport(file), preview);
  await assert.rejects(crm.previewImport(new File(['fixture'], '模板.xls')), /xlsx/);
  await assert.rejects(crm.commitImport(preview), /导入/);
  result = { ...preview, status: 'COMMITTED', version: 2, imported: 1 };
  assert.equal((await crm.commitImport(preview)).imported, 1);
});
