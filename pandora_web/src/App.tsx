import { BrowserRouter, Routes, Route, Navigate, useLocation } from 'react-router-dom';
import { Login, Layout, NotFound } from './pages/Login';
import { Users } from './pages/Users';
import { Org } from './pages/Pages';
import { Matters } from './pages/Matters';
import { Audits } from './pages/Audits';
import { Customers } from './pages/Customers';
import { LegacyImport } from './pages/MallManagement';
import './crm.css';

function LegacyCustomers() {
  const { search, hash } = useLocation();
  return <Navigate replace to={{ pathname: '/customers', search, hash }} />;
}

function LegacyMall() {
  const { search, hash } = useLocation();
  const params = new URLSearchParams(search);
  const tab = params.get('tab');
  // 原商城会员视图已并入客户档案，不再作为独立标签保留。
  if (!tab || !['orders', 'import', 'batches'].includes(tab)) params.delete('tab');
  if (params.get('tab') !== 'import') params.delete('batch');
  const query = params.toString();
  return <Navigate replace to={{ pathname: '/customers', search: query ? '?' + query : '', hash }} />;
}

export default function App() {
  return (
    <BrowserRouter>
      <Routes>
        <Route path="/login" element={<Login />} />
        <Route path="/users" element={<Layout><Users /></Layout>} />
        <Route path="/org" element={<Layout><Org /></Layout>} />
        <Route path="/matters" element={<Layout><Matters /></Layout>} />
        <Route path="/audits" element={<Layout><Audits /></Layout>} />
        <Route path="/benefits" element={<Navigate replace to="/customers" />} />
        <Route path="/customers" element={<Layout><Customers /></Layout>} />
        <Route path="/crm/customers" element={<LegacyCustomers />} />
        <Route path="/customer-audits" element={<Navigate replace to="/audits?tab=customers" />} />
        <Route path="/mall" element={<LegacyMall />} />
        <Route path="/mall-imports" element={<LegacyImport />} />
        <Route path="/" element={<Navigate to="/login" />} />
        <Route path="*" element={<NotFound />} />
      </Routes>
    </BrowserRouter>
  );
}
