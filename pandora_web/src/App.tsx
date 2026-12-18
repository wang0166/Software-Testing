import { BrowserRouter, Routes, Route, Navigate } from 'react-router-dom';
import { Login, Layout, NotFound } from './pages/Login';
import { Users } from './pages/Users';
import { Org } from './pages/Pages';
import { Matters } from './pages/Matters';
import { Audits } from './pages/Audits';
import { Finance } from './pages/BusinessReviews';
import { CustomerManagement } from './pages/CustomerManagement';
import { Benefits } from './pages/Benefits';
import { Mall, LegacyMallImports } from './pages/Mall';
import { ContractReviews } from './pages/ContractReviews';
import { ContractReviewQueue, EmployeeContractMaterials } from './pages/Contracts';
import './crm.css';

export default function App() {
  return (
    <BrowserRouter>
      <Routes>
        <Route path="/login" element={<Login />} />
        <Route path="/users" element={<Layout><Users /></Layout>} />
        <Route path="/users/:employeeId/contracts" element={<Layout><EmployeeContractMaterials /></Layout>} />
        <Route path="/org" element={<Layout><Org /></Layout>} />
        <Route path="/matters" element={<Layout><Matters /></Layout>} />
        <Route path="/crm/customers" element={<Layout><CustomerManagement /></Layout>} />
        <Route path="/mall" element={<Layout><Mall /></Layout>} />
        <Route path="/mall-imports" element={<LegacyMallImports />} />
        <Route path="/benefits" element={<Layout><Benefits /></Layout>} />
        <Route path="/audits" element={<Layout><Audits /></Layout>} />
        <Route path="/finance" element={<Layout><Finance /></Layout>} />
        <Route path="/offline-finance" element={<Navigate to="/finance" replace />} />
        <Route path="/contract-review" element={<Layout><ContractReviewQueue /></Layout>} />
        <Route path="/contract-reviews" element={<Layout><ContractReviews /></Layout>} />
        <Route path="/" element={<Navigate to="/login" />} />
        <Route path="*" element={<NotFound />} />
      </Routes>
    </BrowserRouter>
  );
}
