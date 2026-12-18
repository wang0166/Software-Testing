import { BrowserRouter, Routes, Route, Navigate, useLocation } from 'react-router-dom';
import { Login, Layout, NotFound } from './pages/Login';
import { Users } from './pages/Users';
import { Org } from './pages/Pages';
import { Matters } from './pages/Matters';
import { Audits } from './pages/Audits';
import { Customers } from './pages/Customers';
import { Finance } from './pages/Finance';
import { MallManagement, LegacyImport } from './pages/MallManagement';
import './crm.css';

function LegacyCustomers() {
  const { search, hash } = useLocation();
  return <Navigate replace to={{ pathname: '/customers', search, hash }} />;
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
        <Route path="/benefits" element={<Navigate replace to="/customers?tab=benefits" />} />
        <Route path="/finance" element={<Layout><Finance /></Layout>} />
        <Route path="/offline-finance" element={<Navigate replace to="/finance" />} />
        <Route path="/customers" element={<Layout><Customers /></Layout>} />
        <Route path="/crm/customers" element={<LegacyCustomers />} />
        <Route path="/customer-audits" element={<Navigate replace to="/audits?tab=customers" />} />
        <Route path="/mall" element={<Layout><MallManagement /></Layout>} />
        <Route path="/mall-imports" element={<LegacyImport />} />
        <Route path="/" element={<Navigate to="/login" />} />
        <Route path="*" element={<NotFound />} />
      </Routes>
    </BrowserRouter>
  );
}
