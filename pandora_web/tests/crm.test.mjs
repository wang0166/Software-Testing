import { test, beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { build } from 'esbuild';
import { resolve } from 'node:path';

await build({ stdin: { contents: "export * from './src/api/crm'; export * from './src/api/contracts'; export { setTokens } from './src/api/http';", resolveDir: process.cwd() },
  bundle: true, platform: 'node', format: 'esm', outfile: resolve('dist/tests/crm-bundle.mjs'),
  define: { 'import.meta.env': '{"DEV":false,"VITE_API_BASE":"/api"}' } });
const { crm, contracts, setTokens, classifyCrmFailure } = await import('../dist/tests/crm-bundle.mjs');
const memory = new Map();
globalThis.localStorage = { getItem: key => memory.get(key) ?? null, setItem(key, value) { memory.set(key, value); }, removeItem(key) { memory.delete(key); } };
globalThis.window = new EventTarget();
beforeEach(() => { memory.clear(); globalThis.fetch = async () => { throw new Error('测试不能联网'); }; });

const reply = (data, status = 200) => new Response(JSON.stringify({ data, code: status === 200 ? 0 : status, message: status === 409 ? '状态已变化' : 'ok' }), { status });
const service = { id: 42, customerName: '客户甲', submitterName: '业务员', status: 'PENDING', submittedAt: '2026-12-11T10:00:00+08:00', type: 'BENEFIT_CONFIG', title: '补发权益', amountFen: null, orderNumber: null };
const preview = { id: 'batch-a', fileName: '模板.xlsx', status: 'PREVIEW', version: 1, total: 4, ready: 1, duplicate: 1, invalid: 1, unmatched: 1, imported: 0 };

const employee = { employeeId: 42, employeeName: '员工甲', departmentId: 5, departmentName: '业务部', contractStart: '2026-01-01', contractEnd: '2027-01-01', materialStatus: 'WAITING_UPLOAD', latestMaterialId: null };
const material = { id: 73, employeeId: 42, fileName: '劳动合同.pdf', archiveStatus: 'PENDING_REVIEW', uploadedByName: '员工甲', uploadedAt: '2026-12-11T10:00:00+08:00', reviewedByName: null, reviewedAt: null, reviewNote: '', version: 1 };

test('合同有效期和材料状态分开读取，档案和第 1 页材料不一致时拒绝显示', async () => {
  let current = employee, items = [];
  globalThis.fetch = async path => path.endsWith('/contract-summary') ? reply(current) : reply({ page: 1, size: 20, total: items.length, items });
  const empty = await contracts.employeeMaterials('42', 1);
  assert.equal(empty.employee.contractEnd, '2027-01-01');
  assert.equal(empty.employee.materialStatus, 'WAITING_UPLOAD');
  current = { ...employee, materialStatus: 'ARCHIVED', latestMaterialId: 73 };
  await assert.rejects(contracts.employeeMaterials('42', 1), /不一致/);
  items = [{ ...material, archiveStatus: 'ARCHIVED' }];
  await assert.rejects(contracts.employeeMaterials('42', 1), /审核/);
  current = { ...current, materialStatus: 'PENDING_REVIEW' }; items = [material];
  assert.equal((await contracts.employeeMaterials('42', 1)).materials.items[0].archiveStatus, 'PENDING_REVIEW');
});

test('合同审核列表按部门和状态核对归属，旧状态无法冒充待审核', async () => {
  const filtered = { ...employee, materialStatus: 'PENDING_REVIEW', latestMaterialId: 73 };
  let item = { employee: filtered, material };
  globalThis.fetch = async path => {
    const url = new URL(path, 'http://fixture');
    assert.equal(url.pathname, '/api/hr/contracts/review-queue');
    assert.equal(url.searchParams.get('departmentId'), '5');
    assert.equal(url.searchParams.get('status'), 'PENDING_REVIEW');
    return reply({ page: 1, size: 20, total: 1, items: [item] });
  };
  const query = { departmentId: '5', status: 'PENDING_REVIEW', page: 1 };
  assert.equal((await contracts.queue(query)).items[0].material.id, '73');
  item = { employee: { ...filtered, departmentId: 6 }, material };
  await assert.rejects(contracts.queue(query), /筛选/);
  item = { employee: filtered, material: { ...material, archiveStatus: 'PENDING' } };
  await assert.rejects(contracts.queue(query), /材料状态/);
});

test('合同驳回必填意见，审核回执校验员工、文件和版本，保留 409 冲突', async () => {
  let result = { ...material, archiveStatus: 'NEEDS_SUPPLEMENT', reviewedByName: '审核员', reviewedAt: '2026-12-11T11:00:00+08:00', reviewNote: '补签字页', version: 2 };
  let status = 200, calls = 0;
  globalThis.fetch = async (path, options) => {
    assert.equal(path, '/api/hr/employees/42/contracts/73/review');
    assert.equal(options.method, 'POST');
    assert.deepEqual(JSON.parse(options.body), { version: 1, decision: 'REJECT', note: '补签字页' });
    calls++;
    return reply(result, status);
  };
  await assert.rejects(contracts.review('42', '73', 1, 'REJECT', '  '), /补充要求/);
  assert.equal(calls, 0);
  assert.equal((await contracts.review('42', '73', 1, 'REJECT', ' 补签字页 ')).archiveStatus, 'NEEDS_SUPPLEMENT');
  result = { ...result, employeeId: 44 };
  await assert.rejects(contracts.review('42', '73', 1, 'REJECT', '补签字页'), /审核结果/);
  status = 409;
  await assert.rejects(contracts.review('42', '73', 1, 'REJECT', '补签字页'), error => error.httpStatus === 409);
});

test('合同预览和原件下载走不同接口，预览拒绝主动内容类型', async () => {
  setTokens('test-token');
  const paths = [];
  let type = 'image/png';
  globalThis.fetch = async (path, options) => {
    paths.push(path);
    assert.equal(options.headers.Authorization, 'Bearer test-token');
    return new Response('fixture', { headers: { 'Content-Type': type } });
  };
  assert.equal((await contracts.preview('42', '73')).type, 'image/png');
  type = 'image/svg+xml';
  await assert.rejects(contracts.preview('42', '73'), /预览格式/);
  type = 'application/octet-stream';
  assert.equal((await contracts.download('42', '73')).size, 7);
  assert.deepEqual(paths, ['/api/hr/employees/42/contracts/73/preview', '/api/hr/employees/42/contracts/73/preview', '/api/hr/employees/42/contracts/73/content']);
});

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

const customer = { id: 7, name: '客户甲', category: 'COMPANY', business: '商城', memberTier: '金卡', memberStatus: 'ACTIVE', ownerId: 42, lastFollowUpAt: null };

test('客户列表按服务器分页解析，筛选不符不当作结果', async () => {
  let items = [customer];
  globalThis.fetch = async path => {
    const url = new URL(path, 'http://fixture');
    assert.equal(url.pathname, '/api/crm/customers');
    assert.equal(url.searchParams.get('memberStatus'), 'ACTIVE');
    assert.equal(url.searchParams.get('followedWithinDays'), '30');
    return reply({ page: 1, size: 20, total: items.length, items });
  };
  const filter = { memberStatus: 'ACTIVE', followedWithinDays: 30 };
  const page = await crm.customers(filter, 1);
  assert.equal(page.items[0].id, '7');
  assert.equal(page.items[0].memberStatus, 'ACTIVE');
  items = [{ ...customer, memberStatus: null }];
  await assert.rejects(crm.customers(filter, 1), /筛选/);
});

test('403 无权限与 404 未部署分开归类，页面据此给出不同说明', async () => {
  globalThis.fetch = async () => reply(null, 403);
  await assert.rejects(crm.mallMembers({ keyword: '', linked: '' }, 1), error => classifyCrmFailure(error) === 'permission');
  globalThis.fetch = async () => reply(null, 404);
  await assert.rejects(crm.mallMembers({ keyword: '', linked: '' }, 1), error => classifyCrmFailure(error) === 'missing');
  globalThis.fetch = async () => reply(null, 409);
  await assert.rejects(crm.mallMembers({ keyword: '', linked: '' }, 1), error => classifyCrmFailure(error) === 'conflict');
  assert.equal(classifyCrmFailure(new Error('字段不完整')), 'other');
});

test('查重命中只返回可展示线索，受限命中不伪造客户', async () => {
  globalThis.fetch = async (path, options) => {
    assert.equal(path, '/api/crm/customers/duplicate-check');
    assert.deepEqual(JSON.parse(options.body), { name: '客户甲', phone: '13800000000' });
    return reply({ items: [{ customer: { id: 7, name: '客户甲' }, matchedFields: ['name', 'phone'] }, { matchedFields: [], reason: '无权限匹配' }] });
  };
  const hits = await crm.duplicateCheck(' 客户甲 ', '13800000000', '');
  assert.equal(hits[0].customer.name, '客户甲');
  assert.equal(hits[1].customer, null);
  assert.equal(hits[1].reason, '无权限匹配');
});

test('权益更新带版本，回执版本未递增或已用量越界都不当成成功', async () => {
  let result = { id: 9, customerId: 7, title: '年卡权益', total: 6, used: 2, serviceStatus: 'IN_PROGRESS', version: 4 };
  globalThis.fetch = async (path, options) => {
    assert.equal(path, '/api/crm/customers/7/benefits/9');
    assert.equal(options.method, 'PUT');
    assert.deepEqual(JSON.parse(options.body), { title: '年卡权益', total: 6, serviceStatus: 'IN_PROGRESS', version: 3 });
    return reply(result);
  };
  const input = { title: '年卡权益', total: 6, serviceStatus: 'IN_PROGRESS' };
  assert.equal((await crm.updateBenefit('7', '9', 3, input)).version, 4);
  result = { ...result, version: 3 };
  await assert.rejects(crm.updateBenefit('7', '9', 3, input), /版本/);
  result = { ...result, total: 6, used: 7 };
  await assert.rejects(crm.updateBenefit('7', '9', 3, input), /不完整/);
});

test('订单关联只认同一订单和选定客户，未关联不伪造会员', async () => {
  const order = { id: 11, orderNumber: 'SO-1', productSummary: '礼盒', amountFen: 12900, status: 'PAID', orderedAt: '2026-12-01T10:00:00+08:00', memberId: null, memberName: '', customerId: null, customerName: null, batchId: null };
  let result = { ...order, customerId: 7, customerName: '客户甲' };
  globalThis.fetch = async (path, options) => {
    assert.equal(path, '/api/crm/mall-orders/11/customer');
    assert.equal(options.method, 'PUT');
    assert.deepEqual(JSON.parse(options.body), { customerId: '7' });
    return reply(result);
  };
  assert.equal((await crm.linkMallOrder('11', '7')).customerId, '7');
  result = { ...result, customerId: 8 };
  await assert.rejects(crm.linkMallOrder('11', '7'), /关联结果/);
});

test('客户审计核对来源与客户编号，缺编号的记录不展示', async () => {
  const entry = { id: 3, customerId: 7, customerName: '客户甲', action: '调整负责人', operatorName: '管理员', createdAt: '2026-12-18T10:00:00+08:00', summary: '', source: 'WEB', changes: [] };
  let items = [entry];
  globalThis.fetch = async path => {
    const url = new URL(path, 'http://fixture');
    assert.equal(url.pathname, '/api/crm/customer-audits');
    assert.equal(url.searchParams.get('source'), 'WEB');
    return reply({ page: 1, size: 20, total: items.length, items });
  };
  const filter = { source: 'WEB' };
  assert.equal((await crm.customerAudits(filter, 1)).items[0].operatorName, '管理员');
  items = [{ ...entry, source: 'MOBILE' }];
  await assert.rejects(crm.customerAudits(filter, 1), /来源/);
  items = [{ ...entry, customerId: null }];
  await assert.rejects(crm.customerAudits(filter, 1), /客户编号/);
});
