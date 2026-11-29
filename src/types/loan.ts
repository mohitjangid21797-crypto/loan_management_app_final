export enum LoanType {
  simple = 'simple',
  compound = 'compound',
}

export enum LoanStatus {
  active = 'active',
  completed = 'completed',
}

export enum EmiStatus {
  pending = 'pending',
  paid = 'paid',
  overdue = 'overdue',
}

export enum LedgerKind {
  disbursement = 'disbursement',
  payment = 'payment',
}

export type ThemeMode = 'light' | 'dark' | 'system';

export interface LenderProfile {
  name: string;
  mobile: string;
  email: string;
  avatarIndex: number;
  photoPath: string | null;
}

export function getLenderInitials(name: string): string {
  const parts = name.trim().split(/\s+/).filter(Boolean);
  if (parts.length === 0) return 'LW';
  if (parts.length === 1) return parts[0].slice(0, 2).toUpperCase();
  return `${parts[0][0]}${parts[1][0]}`.toUpperCase();
}

export interface Customer {
  id: string;
  name: string;
  mobile: string;
  email: string;
  location: string;
  createdAt: string; // ISO string
  deletedAt: string | null; // ISO string or null
}

export interface Loan {
  id: string;
  customerId: string;
  principalPaise: number;
  monthlyRatePercent: number;
  tenureMonths: number;
  loanType: LoanType;
  startDate: string; // ISO UTC midnight string
  monthlyEmiPaise: number;
  totalInterestPaise: number;
  totalPayablePaise: number;
  status: LoanStatus;
  createdAt: string; // ISO string
}

export interface EmiScheduleItem {
  id: string;
  loanId: string;
  installmentNo: number;
  dueDate: string; // ISO UTC midnight string
  emiPaise: number;
  principalPartPaise: number;
  interestPartPaise: number;
  remainingBalancePaise: number;
  isPaid: boolean;
  paidDate: string | null; // ISO UTC midnight string or null
}

export interface LedgerEntry {
  id: string;
  customerId: string;
  loanId: string;
  kind: LedgerKind;
  title: string;
  debitPaise: number;
  creditPaise: number;
  balanceAfterPaise: number;
  entryDate: string; // ISO string
}

export interface LoanDocumentSnapshot {
  loanId: string;
  lenderName: string;
  lenderMobile: string;
  lenderEmail: string;
  borrowerName: string;
  borrowerMobile: string;
  borrowerLocation: string;
  principalPaise: number;
  monthlyRatePercent: number;
  tenureMonths: number;
  loanType: LoanType;
  startDate: string; // ISO UTC midnight string
  monthlyEmiPaise: number;
  totalInterestPaise: number;
  totalPayablePaise: number;
  statusText: string;
  schedule: EmiScheduleItem[];
}

export interface LoanDocument {
  id: string;
  loanId: string;
  customerId: string;
  customerName: string;
  customerMobile: string;
  languageCode: string;
  pageCount: number;
  emiInstallmentNo: number | null;
  snapshot: LoanDocumentSnapshot;
  createdAt: string; // ISO string
  updatedAt: string; // ISO string
}

export interface LoanItem {
  id: string;
  borrowerName: string;
  borrowerInitials: string;
  amount: number;
  emiAmount: number;
  nextDueDate: Date;
  status: LoanStatus;
}

export interface OverdueEmiItem {
  id: string;
  loanId: string;
  borrowerName: string;
  amountDue: number;
  dueDate: Date;
}

export interface DashboardSummaryData {
  totalLent: number;
  activeLoansCount: number;
  customersCount: number;
  emisDueThisMonth: number;
  collectedThisMonth: number;
  pendingThisMonth: number;
  monthlyGrowthPercent: number | null;
  recentLoans: LoanItem[];
  overdueEmis: OverdueEmiItem[];
}

export interface EmiCalculationResult {
  monthlyEmiPaise: number;
  totalInterestPaise: number;
  totalPayablePaise: number;
  schedule: EmiScheduleItem[];
}

export interface EncryptedBackupRecord {
  id: string;
  name: string;
  createdTime: string; // ISO string
  sizeBytes: number;
  base64Payload: string;
}

export type AppScreen =
  | { name: 'dashboard' }
  | { name: 'add_edit_customer'; customerId?: string; prefilledMobile?: string; returnTarget?: 'create_loan' }
  | { name: 'customer_detail'; customerId: string }
  | { name: 'create_loan'; preselectedCustomerId?: string; prefillPrincipalPaise?: number; prefillMonthlyRate?: number; prefillTenureMonths?: number; prefillLoanType?: LoanType }
  | { name: 'loan_overview'; loanId: string }
  | { name: 'emi_calculator' }
  | { name: 'documents' }
  | { name: 'document_viewer'; documentId: string }
  | { name: 'edit_pdf'; documentId: string }
  | { name: 'backup_restore' };
