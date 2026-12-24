import { test, beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { build } from 'esbuild';
import { resolve } from 'node:path';
import { createDebugBackend } from './debug-fixture.mjs';

// 将浏览器模块打包为独立测试入口，不依赖新增测试框架。
const outfile = resolve('dist/tests/api-bundle.mjs');
await build({ stdin: { contents: "export * from './src/api/client'; export * from './src/api/http'; export * from './src/api/capabilities'; export * from './src/api/debug'; export * from './src/api/debugAutomation'; export * from './src/api/employeeHandover'; export { toCSV } from './src/utils/export'; export * from './src/utils/matterTime'; export * from './src/utils/identity'; export { nameError, passwordError, generateStrongPassword } from './src/utils/userValidation';", resolveDir: process.cwd() },
  bundle: true, platform: 'node', format: 'esm', outfile, define: { 'import.meta.env': '{"DEV":true,"VITE_API_BASE":"/api","VITE_USE_MOCK":"false"}' } });
const { api, request, requestPage, setTokens, getToken, setMockMode, supports, BACKEND_CAPABILITIES, mockTeams, mockUsers, formatMatterTime, splitMatterTime, nameError, passwordError, generateStrongPassword, DEBUG_ENDPOINTS, redactDebugData, runAutomaticDebug, getEmployeeDisableCheck, toCSV } = await import(new URL('../dist/tests/api-bundle.mjs', import.meta.url));
const memory = new Map();
globalThis.localStorage = { getItem: key => memory.get(key) ?? null, setItem: (key, value) => memory.set(key, String(value)), removeItem: key => memory.delete(key) };
globalThis.window = new EventTarget();
const response = (data, status = 200, code = 0) => new Response(JSON.stringify({ code, message: code ? '测试错误' : 'ok', data }), { status });
beforeEach(() => { memory.clear(); Object.assign(BACKEND_CAPABILITIES, { users: true, organization: true, audits: true, matterWrite: true }); globalThis.fetch = async () => { throw new Error('测试不允许真实联网'); }; });

test('停用预检按员工获取待交接任务数和当前交接单', async () => {
  let result = { userId: 42, pendingTaskCount: 0, handover: null };
  globalThis.fetch = async (path, options) => {
    assert.equal(path, '/api/users/42/disable-check');
    assert.equal(options.method ?? 'GET', 'GET');
    assert.equal(options.cache, 'no-store');
    return response(result);
  };
  assert.deepEqual(await getEmployeeDisableCheck('42'), { pendingTaskCount: 0, handover: null });
  result = { userId: '42', pendingTaskCount: 2, handover: { id: '301', originalUserId: 42, recipientId: 47, recipientName: '接收人甲', status: 'PENDING' } };
  assert.deepEqual(await getEmployeeDisableCheck('42'), {
    pendingTaskCount: 2,
    handover: { id: '301', originalUserId: '42', recipientId: '47', recipientName: '接收人甲', status: 'PENDING' },
  });
});

test('停用预检失败或数据不完整不会被当成无任务', async () => {
  const valid = { userId: 42, pendingTaskCount: 0, handover: null };
  globalThis.fetch = async () => response(null, 404, 40401);
  await assert.rejects(getEmployeeDisableCheck('42'), /停用预检接口/);
  for (const result of [
    { ...valid, userId: 43 }, { ...valid, pendingTaskCount: null },
    { ...valid, pendingTaskCount: -1 }, { ...valid, pendingTaskCount: '0' },
    { ...valid, handover: undefined },
    { ...valid, handover: { id: 301, originalUserId: 43, recipientId: 47, recipientName: '接收人甲', status: 'COMPLETED' } },
    { ...valid, handover: { id: 301, originalUserId: 42, recipientId: 47, recipientName: '', status: 'PENDING' } },
  ]) {
    globalThis.fetch = async () => response(result);
    await assert.rejects(getEmployeeDisableCheck('42'), /预检|交接/);
  }
});

test('默认启用已交付接口，显式关闭能力后不会发请求或转入演示', async () => {
  let calls = 0;
  globalThis.fetch = async () => { calls++; return response({}); };
  assert.equal(supports('users'), true);
  BACKEND_CAPABILITIES.users = false; BACKEND_CAPABILITIES.matterWrite = false;
  await assert.rejects(api.listUsers(), /尚未提供/);
  await assert.rejects(api.createMatter({ title: '事项', content: '备注', sortOrder: 1 }), /尚未提供/);
  assert.equal(calls, 0);
});

test('认证使用真实角色和权限，公开登录请求不携带旧令牌', async () => {
  setTokens('old');
  globalThis.fetch = async (_url, init) => {
    assert.equal(init.headers.Authorization, undefined);
    return response({ accessToken: 'test-access', refreshToken: 'test-refresh', user: { username: 'admin', role: 'ADMIN', permissions: ['content:read'] } });
  };
  await api.login('admin', 'test-only');
  assert.equal(getToken(), 'test-access');
  assert.deepEqual(api.permissions(), ['content:read']);
});

test('空部门仍从公司接口获取真实公司 ID，不假定公司编号为 1', async () => {
  const urls = [];
  globalThis.fetch = async url => {
    urls.push(url);
    return response(url === '/api/companies' ? [{ id: 41, name: '测试公司' }] : []);
  };
  assert.deepEqual(await api.listCompanies(), [{ id: '41', name: '测试公司' }]);
  assert.deepEqual(await api.listDepartments(), []);
  assert.deepEqual(urls, ['/api/companies', '/api/departments']);
});

test('部门与团队拒绝纯数字或符号的名称和介绍，允许含文字的名称以及留空介绍', async () => {
  const writes = [];
  globalThis.fetch = async (url, options) => {
    if (!options.method) return response([]);
    writes.push({ url, body: JSON.parse(options.body) });
    return response({ id: 42 });
  };
  for (const input of ['11111111111111', '１２３４５', ' @-! ']) {
    await assert.rejects(api.createDepartment(input, 7), /名称须包含文字/);
    await assert.rejects(api.createTeam('研发2组', 6, input), /介绍须包含文字/);
  }
  assert.equal(writes.length, 0);
  await api.createDepartment(' 研发2部 ', 7, ' 支持 2 条产品线 ');
  await api.createTeam(' QA-2 ', 6, ' ');
  assert.deepEqual(writes, [
    { url: '/api/departments', body: { name: '研发2部', description: '支持 2 条产品线', companyId: 7 } },
    { url: '/api/teams', body: { name: 'QA-2', description: '', departmentId: 6 } },
  ]);
});

test('创建组织前查最新名称，同级拒绝大小写、全半角和空白变体，跨部门同名仍可创建', async () => {
  const writes = [];
  globalThis.fetch = async (url, options) => {
    if (options.method === 'POST') { writes.push(url); return response({ id: 76 }); }
    assert.equal(options.cache, 'no-store');
    if (url === '/api/departments') return response([{ id: 3, companyId: 1, name: '研发  2部' }]);
    if (url === '/api/teams') return response([{ id: 6, departmentId: 3, name: 'QA  2组' }]);
    throw new Error('未预期的路径');
  };
  await assert.rejects(api.createDepartment(' 研发　２部 ', 1), /已有同名记录/);
  await assert.rejects(api.createTeam(' ｑａ　２组 ', 3), /已有同名记录/);
  assert.deepEqual(writes, []);
  await api.createTeam('ｑａ　２组', 4);
  assert.deepEqual(writes, ['/api/teams']);
});

test('拒绝非管理员登录且不残留身份', async () => {
  globalThis.fetch = async () => response({ accessToken: 'test', user: { username: 'employee', role: 'EMPLOYEE' } });
  await assert.rejects(api.login('employee', 'test-only'), /仅允许管理员/);
  assert.equal(getToken(), '');
});

test('事项分页保留 total、page、size，数字 ID 转为稳定字符串', async () => {
  let path;
  globalThis.fetch = async url => { path = url; return response({ items: [{ id: 42, title: '事项', content: '内容', sortOrder: 2 }], total: 31, page: 2, size: 10 }); };
  const data = await api.listMatters(2, 10);
  assert.equal(path, '/api/company-matters?page=2&size=10');
  assert.equal(data.items[0].id, '42'); assert.equal(data.total, 31); assert.equal(data.page, 2);
  assert.equal(data.items[0].startDate, undefined); assert.equal(data.items[0].deadline, undefined);
});

test('空分页是成功结果，响应缺字段或 HTML 不冒充空数据', async () => {
  globalThis.fetch = async () => response({ items: [], page: 1, size: 10, total: 0 });
  assert.deepEqual((await requestPage('/test')).items, []);
  globalThis.fetch = async () => response({ items: [] });
  await assert.rejects(requestPage('/test'), /分页响应/);
  globalThis.fetch = async () => new Response('<html>wrong server</html>');
  await assert.rejects(request('/test'), /响应格式/);
});

test('403 不清登录，500、网络和业务失败不返回模拟成功', async () => {
  setTokens('test');
  globalThis.fetch = async () => response(null, 403, 40301);
  await assert.rejects(request('/test'), error => error.httpStatus === 403);
  assert.equal(getToken(), 'test');
  globalThis.fetch = async () => response(null, 500, 50000);
  await assert.rejects(request('/test'));
  globalThis.fetch = async () => response(null, 200, 40001);
  await assert.rejects(request('/test'));
  globalThis.fetch = async () => { throw new Error('network'); };
  await assert.rejects(request('/test'), /网络异常/);
});

test('代理无法连接后端时提示检查服务，保留后端的登录错误', async () => {
  globalThis.fetch = async () => new Response('Bad Gateway', { status: 502 });
  await assert.rejects(api.login('admin', 'test-only'), /后端是否已启动及 \/api 代理配置/);
  globalThis.fetch = async () => response(null, 401, 40101);
  await assert.rejects(api.login('admin', 'test-only'), /测试错误/);
});

test('过期响应清理令牌、用户与权限，并通知页面重新登录', async () => {
  setTokens('test', 'test-refresh'); memory.set('pandora-role', 'ADMIN'); memory.set('pandora-permissions', '["user:manage"]');
  let expired = false;
  window.addEventListener('pandora-session-expired', () => { expired = true; }, { once: true });
  globalThis.fetch = async () => response(null, 401, 40102);
  await assert.rejects(request('/auth/me'));
  assert.equal(expired, true); assert.equal(getToken(), ''); assert.deepEqual(api.permissions(), []); assert.equal(api.currentRole(), '');
});

test('切换模式清理身份；演示事项新增编辑和组织新增能够重新查询', async () => {
  setTokens('test'); setMockMode(true); assert.equal(getToken(), '');
  const dates = { startDate: '2026-10-29T09:00:00+08:00', deadline: '2026-11-05T18:00:00+08:00' };
  const created = await api.createMatter({ title: '测试事项', content: '原备注', sortOrder: 50, ...dates });
  await api.updateMatter(String(created.id), { title: '测试事项', content: '新备注', sortOrder: 50, ...dates });
  const matter = (await api.listMatters(1, 100)).items.find(x => x.id === String(created.id));
  assert.equal(matter.content, '新备注'); assert.equal(matter.startDate, dates.startDate); assert.equal(matter.deadline, dates.deadline);
  const unit = await api.createDepartment('测试部门', 1, '介绍');
  assert.ok((await api.listDepartments()).some(x => x.id === String(unit.id)));
  await api.deleteUnit('departments', String(unit.id));
  assert.ok(!(await api.listDepartments()).some(x => x.id === String(unit.id)));
});

test('创建请求同时携带手机号、手动账户名和原样初始密码，不额外发送表单状态', async () => {
  // 仅对内存中的测试模块临时开放，生产能力开关不变；测试不访问真实后端。
  BACKEND_CAPABILITIES.users = true;
  const initialPassword = 'Test-only!Pass42#';
  let called = false;
  globalThis.fetch = async (url, init) => {
    called = true;
    assert.equal(url, '/api/users'); assert.equal(init.method, 'POST');
    assert.deepEqual(JSON.parse(init.body), {
      username: 'custom_account', password: initialPassword, realName: '测试用户', role: 'EMPLOYEE',
      phone: '13000000000', departmentId: 2, teamId: 3, idNumber: '99000020000101008X', gender: '女',
    });
    return response({ id: 123 });
  };
  try {
    assert.deepEqual(await api.createUser({ username: ' custom_account ', password: initialPassword,
      realName: ' 测试用户 ', role: '组员', phone: ' 13000000000 ', departmentId: 2, teamId: 3,
      idNumber: ' 99000020000101008x ', gender: '女', usernameEdited: true }), { id: 123 });
    assert.ok(called);
    assert.ok(!JSON.stringify([...memory]).includes(initialPassword));
  } finally { BACKEND_CAPABILITIES.users = false; }
});

test('用户详情与列表保留扩展资料，同时丢弃响应中的凭据字段', async () => {
  BACKEND_CAPABILITIES.users = true;
  const raw = { id: 123, username: 'custom_account', realName: '测试用户', role: 'EMPLOYEE', status: 'ACTIVE',
    departmentId: 2, teamId: 3, phone: '13000000000', gender: '女', idNumber: '', passwordHash: 'must-not-escape' };
  globalThis.fetch = async url => response(url.includes('?') ? { items: [raw], page: 1, size: 20, total: 1 } : raw);
  try {
    const detail = await api.getUser('123');
    const row = (await api.listUsers()).items[0];
    for (const item of [detail, row]) {
      assert.equal(item.id, '123'); assert.equal(item.phone, raw.phone); assert.equal(item.gender, raw.gender);
      assert.equal(item.idNumber, raw.idNumber); assert.equal(item.username, 'custom_account');
      assert.equal(item.status, '启用'); assert.equal('passwordHash' in item, false); assert.equal('password' in item, false);
      assert.equal(item.departmentId, '2'); assert.equal(item.teamId, '3');
    }
  } finally { BACKEND_CAPABILITIES.users = false; }
});

test('用户列表拒绝与部门或团队筛选不符的整页结果', async () => {
  const member = { id: 81, username: 'test_member', realName: '测试成员', role: 'EMPLOYEE', status: 'ACTIVE', departmentId: 5, teamId: 12 };
  let items = [member];
  globalThis.fetch = async url => {
    const query = new URL(url, 'http://test').searchParams;
    assert.equal(query.get('departmentId'), '5');
    assert.equal(query.get('teamId'), '12');
    return response({ items, page: 1, size: 20, total: items.length });
  };
  const matches = await api.listUsers({ departmentId: '5', teamId: '12' });
  assert.equal(matches.items[0].id, '81');
  items = [member, { ...member, id: 82, departmentId: 6 }];
  await assert.rejects(api.listUsers({ departmentId: '5', teamId: '12' }), /部门归属/);
  items = [{ ...member, teamId: null }];
  await assert.rejects(api.listUsers({ departmentId: '5', teamId: '12' }), /团队归属/);
  items = [];
  assert.equal((await api.listUsers({ departmentId: '5', teamId: '12' })).total, 0);
});

test('用户 CSV 保护可能被识别成公式的文本并保留字段边界', () => {
  const text = toCSV([['账号', '研发, 一组', '名称含"引号"'], ['=研发组', '  ＋预览组', '-已停用', '@示例', '\t测试', '\n测试']]);
  assert.equal(text, '"账号","研发, 一组","名称含""引号"""\r\n"\t=研发组","\t  ＋预览组","\t-已停用","\t@示例","\t\t测试","\t\n测试"');
});

test('团队查询传稳定 ID、搜索与分页，真实模式不混入本地演示成员', async () => {
  BACKEND_CAPABILITIES.users = true;
  memory.set('pandora-web-users-local', JSON.stringify([{ id: 'local-only', name: '不应出现', teamId: '3' }]));
  globalThis.fetch = async url => {
    const query = new URL(url, 'http://test').searchParams;
    assert.equal(query.get('teamId'), '3'); assert.equal(query.get('keyword'), '测试');
    assert.equal(query.get('page'), '2'); assert.equal(query.get('size'), '5');
    return response({ items: [{ id: 123, username: 'test_member', realName: '测试成员', role: 'EMPLOYEE', status: 'ACTIVE', departmentId: 2, teamId: 3 }], page: 2, size: 5, total: 6 });
  };
  try {
    const data = await api.listTeamMembers('3', { keyword: '测试', page: 2, size: 5 });
    assert.equal(data.total, 6); assert.equal(data.page, 2); assert.equal(data.items.length, 1);
    assert.equal(data.items[0].id, '123'); assert.equal(data.items[0].teamId, '3');
    globalThis.fetch = async () => response({ items: [{ id: 1, username: 'other', realName: '其他团队', role: 'EMPLOYEE', status: 'ACTIVE', teamId: 4 }], page: 1, size: 5, total: 1 });
    await assert.rejects(api.listTeamMembers('3'), /团队归属/);
    globalThis.fetch = async () => response(null, 500, 50000);
    await assert.rejects(api.listTeamMembers('3'));
  } finally { BACKEND_CAPABILITIES.users = false; }
});

test('演示团队成员包含负责人，合并新增、转组、停用与移除记录，并按 ID 隔离同名团队', async () => {
  setMockMode(true);
  const teamCount = mockTeams.length, userCount = mockUsers.length;
  mockTeams.push({ id: 'same-name-team', name: '如来佛组', parentId: '3' });
  mockUsers.push({ id: 'other-team-member', username: 'other_member', name: '其他团队成员', dept: '技术部', team: '如来佛组', role: '组员', status: '启用', departmentId: '3', teamId: 'same-name-team' });
  memory.set('pandora-web-users-local', JSON.stringify([
    { id: 'local-new', username: 'new_member', name: '新增成员', dept: '产品部', team: '如来佛组', role: '组员', status: '启用', departmentId: '2', teamId: '1' },
    { id: 'local-no-team', username: 'changed_role', name: '改任负责人', dept: '产品部', team: '如来佛组', role: '组员', status: '启用', departmentId: '2', teamId: '1' },
  ]));
  memory.set('pandora-web-users-removed', '["u-07"]');
  memory.set('pandora-web-users-status', '{"u-10":"停用"}');
  memory.set('pandora-web-users-edits', JSON.stringify({
    'u-04': { dept: '产品部', team: '观音组', departmentId: '2', teamId: '2' },
    'local-no-team': { dept: '-', team: '-', role: '管理员', departmentId: null, teamId: null },
  }));
  try {
    const one = await api.listTeamMembers('1', { size: 100 });
    assert.ok(one.items.some(user => user.id === 'local-new'));
    for (const id of ['u-07', 'u-04', 'other-team-member', 'local-no-team']) assert.ok(!one.items.some(user => user.id === id));
    const two = await api.listTeamMembers('2', { size: 100 });
    assert.ok(two.items.some(user => user.id === 'u-04' && user.role === '组长'));
    assert.ok(two.items.some(user => user.id === 'u-10' && user.status === '停用'));
    const filtered = await api.listTeamMembers('1', { keyword: 'new_member' });
    assert.equal(filtered.total, 1); assert.equal(filtered.items[0].name, '新增成员');
    const first = await api.listTeamMembers('2', { page: 1, size: 2 });
    const next = await api.listTeamMembers('2', { page: 2, size: 2 });
    assert.equal(first.total, two.total); assert.equal(first.items.length, 2);
    assert.ok(next.items.every(user => !first.items.some(other => other.id === user.id)));
    assert.equal((await api.listTeamMembers('1', { keyword: '不存在的成员' })).total, 0);
  } finally { mockTeams.splice(teamCount); mockUsers.splice(userCount); }
});

test('事项只接受上海时区整点；拒绝缺失小时、非法日期、非零分钟和同日倒序', async () => {
  BACKEND_CAPABILITIES.matterWrite = true;
  let calls = 0;
  const input = { title: ' 时间测试 ', content: ' 备注 ', sortOrder: 1, startDate: '2026-10-29T09:00:00+08:00', deadline: '2026-10-29T09:00:00+08:00' };
  globalThis.fetch = async (url, init) => {
    if (url === '/api/company-matters?page=1&size=1') return response({ items: [], page: 1, size: 1, total: 0 });
    calls++;
    assert.equal(url, '/api/company-matters'); assert.equal(init.method, 'POST');
    assert.deepEqual(JSON.parse(init.body), { ...input, title: '时间测试', content: '备注' });
    return response({ id: 50 });
  };
  try {
    for (const startDate of ['', '2026-10-29', '2026-02-30T09:00:00+08:00', '2026-10-29T24:00:00+08:00', '2026-10-29T09:30:00+08:00', '2026-10-29T09:00:01+08:00', '2026-10-29T09:00:00Z']) {
      await assert.rejects(api.createMatter({ ...input, startDate }), /有效的开始时间/);
    }
    await assert.rejects(api.updateMatter('50', { ...input, deadline: '2026-10-29T08:00:00+08:00' }), /不得早于/);
    await assert.rejects(api.updateMatter('50', { ...input, deadline: '2026-10-28T23:00:00+08:00' }), /不得早于/);
    assert.equal(calls, 0);
    assert.deepEqual(await api.createMatter({ ...input, internalState: true }), { id: 50 });
    assert.equal(calls, 1);
    globalThis.fetch = async (url, init) => {
      assert.equal(url, '/api/company-matters/50'); assert.equal(init.method, 'PUT');
      assert.equal(JSON.parse(init.body).deadline, '2026-10-30T00:00:00+08:00');
      return response({});
    };
    await api.updateMatter('50', { ...input, deadline: '2026-10-30T00:00:00+08:00' });
  } finally { BACKEND_CAPABILITIES.matterWrite = false; }
});

test('事件纪历史负排序可读取，新增及编辑只提交范围内的正整数', async () => {
  const writes = [];
  const input = { title: ' 排序边界 ', content: '备注', startDate: '2026-11-26T09:00:00+08:00', deadline: '2026-11-26T09:00:00+08:00' };
  globalThis.fetch = async (url, options) => {
    if (options.method === 'POST' || options.method === 'PUT') {
      writes.push({ method: options.method, value: JSON.parse(options.body).sortOrder });
      return response({ id: 2 });
    }
    const size = Number(new URL(url, 'http://test').searchParams.get('size'));
    return response({ items: [{ id: 1, ...input, sortOrder: -2 }], page: 1, size, total: 1 });
  };
  assert.equal((await api.listMatters()).items[0].sortOrder, -2);
  for (const sortOrder of [-2, -1, 0, 3.5, NaN, 2147483648]) {
    await assert.rejects(api.createMatter({ ...input, sortOrder }), /请输入 1 到 2147483647/);
    await assert.rejects(api.updateMatter('1', { ...input, sortOrder }), /请输入 1 到 2147483647/);
  }
  assert.deepEqual(writes, []);
  await api.createMatter({ ...input, sortOrder: 1 });
  await api.updateMatter('1', { ...input, sortOrder: 2 });
  await api.updateMatter('1', { ...input, sortOrder: 2147483647 });
  assert.deepEqual(writes, [{ method: 'POST', value: 1 }, { method: 'PUT', value: 2 }, { method: 'PUT', value: 2147483647 }]);
});

test('姓名校验拦截夹杂符号、数字或表情的值，允许文字和合法连接符', () => {
  for (const name of ['张三', '欧阳娜娜', '阿不都·艾力', '山田・太郎', 'Ana María', 'Jean-Luc', 'Jose\u0301', ' 张三 ']) {
    assert.equal(nameError(name), '');
  }
  for (const name of ['&ww', '张&三', '张3', '张😀', '   ', '·张三', '张三-', '张··三', '张\t三']) {
    assert.notEqual(nameError(name), '');
  }
});

test('密码长度与后端一致，支持超过 72 字节的合规输入和 128 位边界', () => {
  const prefix = 'Aa1!';
  assert.equal(passwordError(prefix + 'x'.repeat(8)), '');
  assert.match(passwordError(prefix + 'x'.repeat(7)), /12/);
  assert.equal(passwordError(prefix + '汉'.repeat(25)), '');
  assert.equal(passwordError(prefix + 'x'.repeat(124)), '');
  assert.match(passwordError(prefix + 'x'.repeat(125)), /128/);
  assert.equal(passwordError(prefix + '🤝'.repeat(62)), '');
  assert.match(passwordError(prefix + '🤝'.repeat(63)), /128/);
});

test('密码拒绝后端规定的空白字符、常见弱密码及缺少英文符号的输入', () => {
  const strong = 'Aa1!Example9';
  for (const character of [' ', '\t', '\u2003', '\u2028', '\u0085']) {
    assert.match(passwordError(strong + character), /空白或控制字符/);
  }
  assert.equal(passwordError(strong + '\u00a0'), '');
  assert.match(passwordError('Password1!@#'), /常见弱密码/);
  assert.match(passwordError('qW3rTy!!!!!!'), /常见弱密码/);
  assert.match(passwordError('Aa1Example9。'), /英文特殊符号/);
  assert.equal(passwordError(generateStrongPassword()), '');
});

test('达到事件纪上限时重新核对服务端总数，阻止新增但保留原有记录的编辑', async () => {
  const methods = [];
  const input = { title: '测试事件', content: '测试内容', sortOrder: 1, startDate: '2026-11-18T09:00:00+08:00', deadline: '2026-11-19T18:00:00+08:00' };
  globalThis.fetch = async (url, options) => {
    methods.push(options.method ?? 'GET');
    if (url === '/api/company-matters?page=1&size=1') return response({ items: [{ id: 1, ...input }], page: 1, size: 1, total: 10 });
    assert.equal(url, '/api/company-matters/1');
    return response(null);
  };
  await assert.rejects(api.createMatter(input), /达到上限/);
  await api.updateMatter('1', input);
  assert.deepEqual(methods, ['GET', 'PUT']);
});

test('身份去重使用完整服务端分页且不把身份证或手机号加入查询参数', async () => {
  const identity = { username: 'new_account', phone: '13000000018', idNumber: '99000020000101008x' };
  const queries = [];
  globalThis.fetch = async url => {
    queries.push(url);
    const page = queries.length;
    const user = page === 1
      ? { id: 1, username: 'other_user', realName: '同名示例', phone: identity.phone }
      : { id: 2, username: 'NEW_ACCOUNT', realName: '同名示例', idNumber: identity.idNumber.toUpperCase(), status: 'DISABLED' };
    return response({ items: [user], page, size: 1, total: 2 });
  };
  assert.deepEqual(new Set(await api.findDuplicateUserFields(identity)), new Set(['phone', 'username', 'idNumber']));
  assert.deepEqual(queries, ['/api/users?page=1&size=100', '/api/users?page=2&size=100']);
  globalThis.fetch = async () => response({ items: [], page: 1, size: 100, total: 2 });
  await assert.rejects(api.findDuplicateUserFields(identity), /分页已变化/);
});

test('编辑身份证号时排除当前用户，停用账号的同号仍占用', async () => {
  const rows = [
    { id: 3, username: 'active', idNumber: '99000020000101008X' },
    { id: 4, username: 'disabled', idNumber: '990000200001010012', status: 'DISABLED' },
  ];
  globalThis.fetch = async () => response({ items: rows, total: 2, page: 1, size: 100 });
  assert.deepEqual(await api.findDuplicateUserFields({ idNumber: '99000020000101008x' }, '3'), []);
  assert.deepEqual(await api.findDuplicateUserFields({ idNumber: '990000200001010012' }, '3'), ['idNumber']);
});

test('旧资料编辑省略身份证号，身份证更正须经同一用户详情回读确认', async () => {
  const requests = [];
  const update = { realName: '更名测试', role: '管理员', departmentId: null, teamId: null };
  const idNumber = '99000020000101008X';
  let result = 'ignore';
  globalThis.fetch = async (url, options) => {
    assert.equal(url, '/api/users/3');
    if (options.method === 'PUT') {
      requests.push(JSON.parse(options.body));
      if (result === 'conflict') return response({ field: 'idNumber' }, 409, 40909);
      return response(null);
    }
    assert.equal(options.cache, 'no-store');
    requests.push('GET');
    return response({ id: result === 'wrong-user' ? 4 : 3, username: 'sample_user', idNumber: result === 'ignore' ? null : idNumber });
  };
  await api.updateUser('3', update);
  assert.deepEqual(requests, [{ ...update, role: 'ADMIN' }]);
  await assert.rejects(api.updateUser('3', { ...update, idNumber: '99000020000230008X' }), /出生日期/);
  assert.equal(requests.length, 1);
  await assert.rejects(api.updateUser('3', { ...update, idNumber: idNumber.toLowerCase() }), /未能回读确认/);
  assert.deepEqual(requests.slice(1), [{ ...update, role: 'ADMIN', idNumber }, 'GET']);
  result = 'wrong-user';
  await assert.rejects(api.updateUser('3', { ...update, idNumber }), /未能回读确认/);
  result = 'conflict';
  await assert.rejects(api.updateUser('3', { ...update, idNumber }), error => error.httpStatus === 409 && error.field === 'idNumber');
  result = 'saved';
  await api.updateUser('3', { ...update, idNumber });
  assert.equal(requests.at(-1), 'GET');
});

test('旧纯日期显示和编辑不补造小时，整点显示保留北京时间', () => {
  assert.equal(formatMatterTime(undefined), '未设置');
  assert.equal(formatMatterTime('2026-12-10'), '2026-12-10');
  assert.deepEqual(splitMatterTime('2026-12-10'), { date: '2026-12-10', hour: '' });
  const time = '2026-10-29T00:00:00+08:00';
  assert.equal(formatMatterTime(time), '2026-10-29 00:00');
  assert.deepEqual(splitMatterTime(time), { date: '2026-10-29', hour: '00' });
  // 非整点旧响应不能在显示时被悄悄截断成整点。
  assert.equal(formatMatterTime('2026-10-29T09:30:00+08:00'), '2026-10-29T09:30:00+08:00');
});

test('演示用户改动统一回显到分页和团队，带新增成员的组织不能删除，密码不落浏览器存储', async () => {
  setMockMode(true);
  const team = await api.createTeam('回归测试团队', 2);
  const teamId = String(team.id);
  const password = 'Regression-only!42';
  const created = await api.createUser({ username: 'regression_member', password, realName: '回归成员', role: 'EMPLOYEE', idNumber: '990000200001010012', phone: '13000000000', departmentId: 2, teamId: Number(team.id) });
  const id = String(created.id);
  try {
    assert.equal((await api.listUsers({ keyword: 'regression_member', size: 1 })).total, 1);
    await assert.rejects(api.createUser({ username: 'regression_member', password, realName: '重名成员', role: 'EMPLOYEE', idNumber: '990000200001010012', phone: '13000000000', departmentId: 2, teamId: Number(team.id) }), /账号已存在/);
    assert.equal((await api.listTeamMembers(teamId)).total, 1);
    await assert.rejects(api.deleteUnit('teams', teamId), /成员/);
    await api.setUserStatus(id, false);
    assert.equal((await api.getUser(id)).status, '停用');
    assert.equal((await api.listUsers({ status: '停用', keyword: 'regression_member' })).total, 1);
    await api.updateUser(id, { realName: '转组成员', departmentId: 2, teamId: 1 });
    assert.equal((await api.listTeamMembers(teamId)).total, 0);
    assert.ok((await api.listTeamMembers('1', { keyword: 'regression_member' })).items.some(user => user.name === '转组成员'));
    await api.resetPassword(id, password);
    assert.ok(!JSON.stringify([...memory]).includes(password));
    api.removeDemoUser(id);
    assert.equal((await api.listUsers({ keyword: 'regression_member' })).total, 0);
    await api.deleteUnit('teams', teamId);
  } finally {
    const index = mockTeams.findIndex(unit => unit.id === teamId);
    if (index >= 0) mockTeams.splice(index, 1);
  }
});

test('真实用户请求发送分页和筛选，不读取或写入演示缓存，也不开放本地删除与重置', async () => {
  BACKEND_CAPABILITIES.users = true;
  memory.set('pandora-web-users-local', '[{"id":"must-not-appear"}]');
  memory.set('pandora-web-users-status', '{"101":"停用"}');
  const before = JSON.stringify([...memory]);
  globalThis.fetch = async (url, init) => {
    if (init.method === 'POST') return response({ id: 102 });
    if (init.method) return response({});
    const query = new URL(url, 'http://test').searchParams;
    assert.equal(query.get('keyword'), 'server'); assert.equal(query.get('role'), 'EMPLOYEE'); assert.equal(query.get('status'), '1');
    assert.equal(query.get('page'), '3'); assert.equal(query.get('size'), '10');
    return response({ items: [{ id: 101, username: 'server', realName: '服务器用户', role: 'EMPLOYEE', status: 'ACTIVE' }], page: 3, size: 10, total: 51 });
  };
  try {
    const data = await api.listUsers({ keyword: 'server', role: '组员', status: '启用', page: 3, size: 10 });
    assert.equal(data.total, 51); assert.equal(data.items.length, 1); assert.equal(data.items[0].status, '启用');
    await api.createUser({ username: 'server_new', realName: '测试', phone: '13000000000', password: 'test-only', role: '组员', idNumber: '990000200001010012' });
    await api.updateUser('101', { realName: '更新' }); await api.setUserStatus('101', false);
    assert.equal(JSON.stringify([...memory]), before);
    assert.throws(() => api.removeDemoUser('101'), /真实模式/);
    assert.throws(() => api.resetDemoUsers(), /真实模式/);
  } finally { BACKEND_CAPABILITIES.users = false; }
});

test('演示缓存容器损坏时可继续读取，并明确恢复基线', async () => {
  setMockMode(true);
  memory.set('pandora-web-users-local', '{}');
  memory.set('pandora-web-users-removed', 'null');
  memory.set('pandora-web-users-edits', '[]');
  memory.set('pandora-web-users-status', 'broken-json');
  assert.equal((await api.listUsers()).total, mockUsers.length);
  api.resetDemoUsers();
  assert.equal(memory.has('pandora-web-users-local'), false);
});

test('审计查询传递操作者、动作和分页，保留具体操作信息且失败不回退演示', async () => {
  BACKEND_CAPABILITIES.audits = true;
  const audit = { id: 'audit-42', actor: 'test_employee', action: '修改日志', target: '工作日志 #123', objectType: 'LOG', time: '2026-10-29T12:00:00+08:00', result: '成功' };
  globalThis.fetch = async url => {
    const query = new URL(url, 'http://test').searchParams;
    assert.equal(query.get('actor'), 'test_employee'); assert.equal(query.get('action'), '修改日志'); assert.equal(query.get('objectType'), 'LOG');
    assert.equal(query.get('page'), '2'); assert.equal(query.get('size'), '10');
    return response({ items: [audit], total: 11, page: 2, size: 10 });
  };
  try {
    const data = await api.listAudits({ actor: 'test_employee', action: '修改日志', page: 2, size: 10 });
    assert.deepEqual(data.items[0], audit); assert.equal(data.total, 11);
    globalThis.fetch = async () => response(null, 500, 50000);
    await assert.rejects(api.listAudits());
  } finally { BACKEND_CAPABILITIES.audits = false; }
});

test('身份证必填、出生日期与校验位检查保持一致', async () => {
  const { identityError, normalizeIdentity } = await import(new URL('../dist/tests/api-bundle.mjs', import.meta.url));
  assert.match(identityError(''), /请填写/);
  assert.equal(identityError(' 99000020000101008x '), '');
  assert.equal(normalizeIdentity(' 99000020000101008x '), '99000020000101008X');
  assert.match(identityError('990000200001010021'), /校验位/);
  assert.match(identityError('990000200002300026'), /出生日期/);
  assert.match(identityError('990000299901010024'), /出生日期/);
});

test('审计筛选和详情使用真实接口，失败不会回退演示', async () => {
  const calls = [];
  globalThis.fetch = async url => {
    calls.push(url);
    return new URL(url, 'http://test').pathname === '/api/audits'
      ? response({ items: [], total: 0, page: 1, size: 10 })
      : response({ id: 12, objectType: 'LOG', changes: [] });
  };
  await api.listAudits({ actor: '测试', objectType: 'LOG', action: '回复点评', from: '2026-10-01', to: '2026-10-31', page: 1, size: 10 });
  const query = new URL(calls[0], 'http://localhost').searchParams;
  assert.deepEqual(Object.fromEntries(query), { page: '1', size: '10', objectType: 'LOG', actor: '测试', action: '回复点评', from: '2026-10-01', to: '2026-10-31' });
  assert.equal((await api.getAudit('12')).id, 12);
  assert.equal(calls[1], '/api/audits/12');
  globalThis.fetch = async () => response(null, 500, 50000);
  await assert.rejects(api.getAudit('12'), /测试错误/);
});

test('操作记录默认限定日志，拒绝查询其他管理业务', async () => {
  const types = [];
  globalThis.fetch = async url => { types.push(new URL(url, 'http://test').searchParams.get('objectType')); return response({ items: [], page: 1, size: 10, total: 0 }); };
  await api.listAudits();
  await api.listAudits({ objectType: '' });
  await api.listAudits({ objectType: 'TASK' });
  assert.deepEqual(types, ['LOG', 'LOG', 'TASK']);
  for (const objectType of ['PERSONAL_TASK', 'USER', 'DEPARTMENT', 'TEAM', 'COMPANY', 'COMPANY_MATTER', 'PASSWORD_REQUEST', 'LOCAL_TEST_BATCH']) {
    await assert.rejects(api.listAudits({ objectType }), /仅支持日志和任务/);
  }
  assert.equal(types.length, 3);
  for (const objectType of ['USER', 'PERSONAL_TASK']) {
    globalThis.fetch = async () => response({ id: 'not-business', objectType, changes: [] });
    await assert.rejects(api.getAudit('not-business'), /仅支持日志和任务/);
  }
});

test('现有审计接口不需要额外范围字段，列表和详情均可读取', async () => {
  const row = { id: 'task-1', objectType: 'TASK', action: '更新进度', source: 'USER' };
  globalThis.fetch = async url => {
    assert.equal(new URL(url, 'http://test').searchParams.has('scope'), false);
    return new URL(url, 'http://test').pathname === '/api/audits'
      ? response({ items: [row], page: 1, size: 10, total: 1 }) : response({ ...row, changes: [] });
  };
  assert.equal((await api.listAudits({ objectType: 'TASK' })).items[0].id, row.id);
  assert.equal((await api.getAudit(row.id)).id, row.id);
});

test('后端未执行审计类型筛选时明确报错，不过滤单页伪造结果', async () => {
  for (const objectType of ['TASK', undefined]) {
    globalThis.fetch = async () => response({ items: [{ id: 'unfiltered-1', objectType }], page: 1, size: 10, total: 99 });
    await assert.rejects(api.listAudits({ objectType: 'LOG' }), /所选业务类型不一致/);
  }
  globalThis.fetch = async () => response({ items: [], page: 1, size: 10, total: 0 });
  assert.equal((await api.listAudits({ objectType: 'LOG' })).total, 0);
});

test('审计详情缺少字段变化时正常显示，异常变化数据明确报错', async () => {
  const record = { objectType: 'LOG', id: 'log-1', actor: '测试操作者', action: '新增日志', target: '工作日志 #1', time: '2026-11-02T09:00:00+08:00', result: 'SUCCESS' };
  for (const changes of [undefined, null, []]) {
    globalThis.fetch = async () => response({ ...record, changes });
    assert.deepEqual((await api.getAudit(record.id)).changes, []);
  }
  for (const changes of [{}, [null], [{ before: null, after: '已修改' }], [{ field: 'status', before: {}, after: 'COMPLETED' }]]) {
    globalThis.fetch = async () => response({ ...record, changes });
    await assert.rejects(api.getAudit(record.id), /字段变化格式不正确/);
  }
  globalThis.fetch = async () => response(null);
  await assert.rejects(api.getAudit(record.id), /详情格式不正确/);
});

test('删除申请可以展示生效结果，管理员只发查询请求', async () => {
  const record = { id: 'deletion-1', actor: '测试派发人', action: '提交删除申请', target: '任务 #42', objectType: 'TASK', objectId: '42', time: '2026-11-02T10:00:00+08:00', result: 'SUCCESS', summary: '删除申请已通过，任务已删除', source: 'USER', changes: [{ field: 'status', before: 'NOT_STARTED', after: 'DELETED' }] };
  const calls = [];
  globalThis.fetch = async (url, options) => {
    calls.push({ url, method: options?.method ?? 'GET' });
    return new URL(url, 'http://test').pathname === '/api/audits'
      ? response({ items: [record], page: 1, size: 10, total: 1 })
      : response(record);
  };
  const list = await api.listAudits({ objectType: 'TASK', page: 1, size: 10 });
  assert.equal(list.items[0].action, '提交删除申请');
  assert.equal(list.items[0].summary, '删除申请已通过，任务已删除');
  assert.deepEqual(await api.getAudit(record.id), record);
  const query = new URL(calls[0].url, 'http://test').searchParams;
  assert.equal(query.get('objectType'), 'TASK'); assert.equal(query.has('action'), false);
  assert.deepEqual(calls.map(call => call.method), ['GET', 'GET']);
});

test('正式构建忽略演示缓存与环境开关，仍要求服务端认证', async () => {
  const productionFile = resolve('dist/tests/production-bundle.mjs');
  await build({ stdin: { contents: "export * from './src/api/client'; export * from './src/api/http';", resolveDir: process.cwd() },
    bundle: true, platform: 'node', format: 'esm', outfile: productionFile,
    define: { 'import.meta.env': '{"DEV":false,"VITE_API_BASE":"/api","VITE_USE_MOCK":"true"}' } });
  const production = await import(new URL('../dist/tests/production-bundle.mjs', import.meta.url));
  memory.set('pandora-mock', '1');
  assert.equal(production.DEVELOPMENT_TOOLS, false);
  assert.equal(production.isMock(), false);
  globalThis.fetch = async () => response(null, 401, 40101);
  await assert.rejects(production.api.login('admin', 'incorrect'), /测试错误/);
  assert.equal(production.isMock(), false);
});

test('联调清单与受测管理员接口的方法和路径一致', async () => {
  const calls = [];
  globalThis.fetch = async (url, init = {}) => {
    const method = init.method ?? 'GET', path = new URL(url, 'http://test').pathname;
    calls.push({ method, path: path.replace(/\/\d+(?=\/|$)/g, '/{id}') });
    if (path === '/api/auth/login') return response({ accessToken: 'fixture-access', refreshToken: 'fixture-refresh', user: { id: 7, username: 'fixture', role: 'ADMIN', permissions: [] } });
    if (path === '/api/auth/me') return response({ id: 7, username: 'fixture', role: 'ADMIN', permissions: [] });
    if (method === 'GET') {
      if (path === '/api/audits/7') return response({ id: 7, objectType: 'LOG', changes: [] });
      if (path === '/api/users/7') return response({ id: 7, username: 'fixture', realName: '测试用户', role: 'EMPLOYEE', status: 1 });
      if (['/api/companies', '/api/departments', '/api/teams'].includes(path)) return response([]);
      return response({ items: [], page: 1, size: 10, total: 0 });
    }
    return response(method === 'POST' && path !== '/api/auth/logout' ? { id: 7 } : null);
  };
  await api.login('fixture', 'fixture-only'); await api.me();
  await api.listUsers(); await api.listTeamMembers('7'); await api.getUser('7');
  await api.createUser({ username: 'fixture', password: 'fixture-only', realName: '测试用户', role: 'EMPLOYEE', phone: '13800000000', idNumber: '11010519491231002X', departmentId: 7, teamId: 7 });
  await api.updateUser('7', { realName: '测试用户', role: 'EMPLOYEE', departmentId: 7, teamId: 7 });
  await api.setUserStatus('7', false); await api.resetPassword('7', 'fixture-only');
  await api.listCompanies(); await api.listDepartments(); await api.listTeams();
  await api.createDepartment('测试部门', 7, '测试'); await api.createTeam('测试团队', 7, '测试');
  await api.deleteUnit('departments', '7'); await api.deleteUnit('teams', '7');
  const matter = { title: '测试事件', content: '测试内容', sortOrder: 1, startDate: '2026-11-18T09:00:00+08:00', deadline: '2026-11-19T18:00:00+08:00' };
  await api.listMatters(); await api.createMatter(matter); await api.updateMatter('7', matter);
  await api.listAudits(); await api.getAudit('7'); await api.logout();
  const unique = new Set(calls.map(call => call.method + ' ' + call.path));
  assert.equal(unique.size, 21);
  for (const call of calls) assert.ok(DEBUG_ENDPOINTS.some(endpoint => endpoint.method === call.method && '/api' + endpoint.path === call.path), call.method + ' ' + call.path);
  for (const endpoint of DEBUG_ENDPOINTS) assert.ok(unique.has(endpoint.method + ' /api' + endpoint.path), endpoint.id);
});

test('自动联调报告隐藏嵌套个人字段、凭据和敏感字段变化', () => {
  const hidden = redactDebugData({ accessToken: 'token-fixture', items: [{ phone: '13800000000', idNumber: '99000020000101008X', realName: '测试用户' }], changes: [{ field: 'idNumber', before: 'old-fixture', after: 'new-fixture' }] });
  assert.equal(hidden.accessToken, '[已隐藏]');
  assert.equal(hidden.items[0].phone, '[已隐藏]');
  assert.equal(hidden.changes[0].after, '[已隐藏]');
  assert.equal(redactDebugData('接口错误 fixture-password', ['fixture-password']), '接口错误 [已隐藏]');
});

test('隔离联调执行清单中的接口并回查，收尾后保留原会话和原业务数据', async () => {
  const backend = createDebugBackend(); globalThis.fetch = backend.fetch;
  setTokens('original-administrator', 'original-refresh');
  const original = structuredClone({ admin: backend.state.users.get(1), employee: backend.state.users.get(2), department: backend.state.departments.get(10), team: backend.state.teams.get(20), matter: backend.state.matters.get(30) });
  const report = await runAutomaticDebug();
  assert.equal(report.phase, 'complete'); assert.equal(report.checks.length, 22);
  assert.ok(report.checks.every(item => item.status === 'passed'), JSON.stringify(report.checks.filter(item => item.status !== 'passed')));
  for (const endpoint of DEBUG_ENDPOINTS) assert.ok(backend.state.calls.some(call => call.method === endpoint.method && call.path.replace(/^\/api/, '').replace(/\/\d+(?=\/|$)/g, '/{id}') === endpoint.path), endpoint.id);
  assert.deepEqual({ admin: backend.state.users.get(1), employee: backend.state.users.get(2), department: backend.state.departments.get(10), team: backend.state.teams.get(20), matter: backend.state.matters.get(30) }, original);
  assert.equal(backend.state.departments.size, 1); assert.equal(backend.state.teams.size, 1);
  const testUser = [...backend.state.users.values()].find(user => user.username.startsWith('it_'));
  assert.equal(testUser.status, 'DISABLED'); assert.equal(testUser.departmentId, null); assert.equal(testUser.teamId, null);
  assert.equal(backend.state.matters.size, 2); assert.equal(backend.state.sessions.size, 0);
  assert.equal(getToken(), 'original-administrator');
  assert.equal(report.retained.length, 2);
  const serialized = JSON.stringify(report);
  for (const call of backend.state.calls) {
    if (call.body?.password) assert.ok(!serialized.includes(call.body.password));
    assert.equal('scope' in call.query, false);
  }
});

test('一键联调某个写接口失败后仍停用测试账号并删除临时组织', async () => {
  const backend = createDebugBackend({ fail: call => call.method === 'PUT' && /^\/api\/users\/\d+$/.test(call.path) && call.body?.role === 'EMPLOYEE' });
  globalThis.fetch = backend.fetch; setTokens('original-administrator', 'original-refresh');
  const report = await runAutomaticDebug();
  assert.equal(report.checks.find(item => item.id === 'users-update').status, 'failed');
  assert.equal(report.checks.find(item => item.id === 'teams-delete').status, 'passed');
  assert.equal(backend.state.departments.size, 1); assert.equal(backend.state.teams.size, 1);
  assert.ok([...backend.state.users.values()].filter(row => row.username.startsWith('it_')).every(row => row.status === 'DISABLED'));
  assert.equal(getToken(), 'original-administrator');
});

test('自动测试不把无审计数据或清理失败算成通过', async () => {
  const backend = createDebugBackend({ noAudits: true, fail: call => call.method === 'DELETE' && call.path.startsWith('/api/teams/') });
  globalThis.fetch = backend.fetch; setTokens('original-administrator', 'original-refresh');
  const report = await runAutomaticDebug();
  assert.equal(report.checks.find(item => item.id === 'audits-get').status, 'skipped');
  assert.equal(report.checks.find(item => item.id === 'teams-delete').status, 'failed');
  assert.ok(report.retained.some(row => row.kind === '测试团队' && row.state.includes('未成功清理')));
  assert.ok(report.retained.some(row => row.kind === '测试部门' && row.state.includes('未成功清理')));
  assert.ok(!backend.state.calls.some(call => call.path.startsWith('/api/audits/')));
});

test('新建接口回传现有用户编号时，自动测试不会修改或停用该用户', async () => {
  const backend = createDebugBackend({ wrongUserId: true }); globalThis.fetch = backend.fetch;
  setTokens('original-administrator', 'original-refresh');
  const original = structuredClone(backend.state.users.get(1));
  const report = await runAutomaticDebug();
  assert.equal(report.checks.find(item => item.id === 'users-create').status, 'failed');
  assert.deepEqual(backend.state.users.get(1), original);
  assert.ok(!backend.state.calls.some(call => call.method !== 'GET' && /^\/api\/users\/(1|2)(?:\/|$)/.test(call.path)));
  assert.ok([...backend.state.users.values()].filter(row => row.username.startsWith('it_')).every(row => row.status === 'DISABLED'));
});

test('停止自动测试后跳过后续业务请求，仍执行测试账号和组织收尾', async () => {
  const backend = createDebugBackend(); globalThis.fetch = backend.fetch;
  setTokens('original-administrator', 'original-refresh'); let stop = false;
  const report = await runAutomaticDebug({ shouldStop: () => stop, onUpdate: next => { if (next.checks.find(row => row.id === 'users-create').status === 'passed') stop = true; } });
  assert.equal(report.phase, 'complete'); assert.equal(report.checks.find(row => row.id === 'matters-create').status, 'skipped');
  assert.equal(backend.state.departments.size, 1); assert.equal(backend.state.teams.size, 1);
  assert.equal(backend.state.matters.size, 1);
  assert.ok([...backend.state.users.values()].filter(row => row.username.startsWith('it_')).every(row => row.status === 'DISABLED'));
});

test('CRM 演示模式只保留示例数据且禁止上传，标准模式失败不回退演示', async () => {
  setMockMode(true);
  const customer = await request('/crm/customers/c-1001');
  assert.equal(customer.name, '林溪');
  assert.equal(customer.userName, '海风小铺');
  const sample = await request('/crm/mall-imports?page=1&size=20');
  assert.equal(sample.items.length, 1);
  assert.equal(sample.items[0].id, 'demo-batch-1');
  assert.equal(sample.items[0].total, 7);
  const rows = await request('/crm/mall-imports/demo-batch-1/rows?status=READY&page=1&size=20');
  assert.equal(rows.items.length, 3);
  await assert.rejects(request('/crm/mall-imports', { method: 'POST', body: new FormData() }), /演示模式仅供查看示例数据，请切换标准模式进行实际导入/);
  await assert.rejects(request('/crm/mall-imports/demo-batch-1/commit', { method: 'POST', body: '{}' }), /演示模式仅供查看示例数据，请切换标准模式进行实际导入/);

  setMockMode(false);
  let calls = 0;
  globalThis.fetch = async () => { calls++; throw new Error('network'); };
  await assert.rejects(request('/crm/mall-imports', { method: 'POST', body: new FormData() }), /网络异常/);
  assert.equal(calls, 1);
  assert.equal(getToken(), '');
});
