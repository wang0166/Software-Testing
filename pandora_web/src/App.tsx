import { BrowserRouter, Routes, Route, Navigate } from 'react-router-dom';
import { Login, Layout, NotFound } from './pages/Login';
import { Users } from './pages/Users';
import { Org } from './pages/Pages';
import { Matters } from './pages/Matters';
import { Audits } from './pages/Audits';
import { CRM_ACCESS } from './api/crm';
import { OfflineOrderFinance, ServiceApprovals } from './pages/BusinessReviews';
import { MallImports } from './pages/MallImports';
import { ContractReviews } from './pages/ContractReviews';
import './crm.css';

export default function App() {
  return (
    <BrowserRouter>
      <Routes>
        <Route path="/login" element={<Login />} />
        <Route path="/users" element={<Layout><Users /></Layout>} />
        <Route path="/org" element={<Layout><Org /></Layout>} />
        <Route path="/matters" element={<Layout><Matters /></Layout>} />
        <Route path="/audits" element={<Layout><Audits /></Layout>} />
        <Route path="/service-approvals" element={<Layout access={CRM_ACCESS.services}><ServiceApprovals /></Layout>} />
        <Route path="/offline-finance" element={<Layout access={CRM_ACCESS.finance}><OfflineOrderFinance /></Layout>} />
        <Route path="/mall-imports" element={<Layout access={CRM_ACCESS.imports}><MallImports /></Layout>} />
        <Route path="/contract-reviews" element={<Layout access={['hr:contract:review']}><ContractReviews /></Layout>} />
        <Route path="/" element={<Navigate to="/login" />} />
        <Route path="*" element={<NotFound />} />
      </Routes>
    </BrowserRouter>
  );
}
