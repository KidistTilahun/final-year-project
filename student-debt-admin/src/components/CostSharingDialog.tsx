import { useState, useEffect } from 'react';
import {
  Button,
  Dialog,
  DialogActions,
  DialogContent,
  DialogTitle,
  TextField,
  Typography,
  Alert,
  Box,
  Table,
  TableBody,
  TableCell,
  TableContainer,
  TableHead,
  TableRow,
  Paper,
  Divider,
  CircularProgress,
  Stack,
  Chip,
  Grid,
} from '@mui/material';
import DownloadIcon from '@mui/icons-material/Download';
import SaveIcon from '@mui/icons-material/Save';
import api from '../services/api';
import { generateCostSharingStatement, pdfMake } from '../utils/costSharingStatement';

// Ethiopian calendar academic years (2011–2018 EC)
const EC_YEARS = ['2011', '2012', '2013', '2014', '2015', '2016', '2017', '2018'];

interface HistoricalPayment {
  academic_year: string;
  amount_in_birr: number;
  receipt_no?: string | null;
}

interface FinancialStatement {
  type: string;
  academicYear: string | null;
  tuitionFullCost: number;
  tuitionSharePercent: number;
  tuitionStudentShare: number;
  boardingCost: number;
  foodCostMonthly: number;
  foodCostAnnual: number;
  totalObligation: number;
  totalPaid: number;
  currentBalance: number;
  isCleared: boolean;
}

interface CostSharingDialogProps {
  open: boolean;
  studentId: number;
  studentName: string;
  onClose: () => void;
  onSaved?: () => void;
}

const fmt = (n: number) =>
  n.toLocaleString('en-ET', { minimumFractionDigits: 2, maximumFractionDigits: 2 });

export default function CostSharingDialog({
  open,
  studentId,
  studentName,
  onClose,
  onSaved,
}: CostSharingDialogProps) {
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState('');
  const [success, setSuccess] = useState('');

  // Full student profile
  const [studentData, setStudentData] = useState<Record<string, any> | null>(null);
  // Financial statement (auto-computed from semester_amounts / cost_shares)
  const [financialStatement, setFinancialStatement] = useState<FinancialStatement | null>(null);

  // Editable profile fields
  const [preparatorySchool, setPreparatorySchool] = useState('');
  const [tin, setTin] = useState('');
  const [region, setRegion] = useState('');
  const [kebele, setKebele] = useState('');

  // Historical payments — keyed by EC year
  const [payments, setPayments] = useState<Record<string, { amount: string; receipt: string }>>(() => {
    const init: Record<string, { amount: string; receipt: string }> = {};
    EC_YEARS.forEach((y) => { init[y] = { amount: '', receipt: '' }; });
    return init;
  });

  useEffect(() => {
    if (open && studentId > 0) loadData();
  }, [open, studentId]); // eslint-disable-line react-hooks/exhaustive-deps

  const loadData = async () => {
    setLoading(true);
    setError('');
    try {
      // Fetch student details + financial statement in parallel
      const [detailsRes, statementRes] = await Promise.all([
        api.get<{ success: boolean; student: Record<string, any> }>(
          `/api/registrar/students/${studentId}/details`
        ),
        api.get<{ success: boolean; statement: FinancialStatement }>(
          `/api/registrar/students/${studentId}/financial-statement?type=semester`
        ).catch(() => null), // non-blocking — statement may not exist yet
      ]);

      const student = detailsRes.data.student;
      setStudentData(student);
      setPreparatorySchool(student.preparatory_school || '');
      setTin(student.tin || '');
      setRegion(student.region || '');
      setKebele(student.kebele || '');

      // Populate historical payment grid from student details
      const newPayments: Record<string, { amount: string; receipt: string }> = {};
      EC_YEARS.forEach((y) => { newPayments[y] = { amount: '', receipt: '' }; });
      const hps = (student.historical_payments || []) as HistoricalPayment[];
      hps.forEach((hp) => {
        const year = String(hp.academic_year).trim();
        if (newPayments[year] !== undefined) {
          newPayments[year] = {
            amount: hp.amount_in_birr > 0 ? String(hp.amount_in_birr) : '',
            receipt: hp.receipt_no || '',
          };
        }
      });
      setPayments(newPayments);

      // Store financial statement if available
      if (statementRes?.data?.statement) {
        setFinancialStatement(statementRes.data.statement);
      } else if (statementRes?.data) {
        // Some backends return the statement directly at root
        const d = statementRes.data as any;
        if (d.tuitionFullCost !== undefined || d.totalObligation !== undefined) {
          setFinancialStatement(d as FinancialStatement);
        }
      }
    } catch (err: any) {
      setError(err.response?.data?.error || 'Failed to load student data');
    } finally {
      setLoading(false);
    }
  };

  const handlePaymentChange = (year: string, field: 'amount' | 'receipt', value: string) => {
    setPayments((prev) => ({ ...prev, [year]: { ...prev[year], [field]: value } }));
  };

  const totalHistoricalPaid = EC_YEARS.reduce((sum, y) => {
    const val = Number(payments[y]?.amount || 0);
    return sum + (Number.isFinite(val) ? val : 0);
  }, 0);

  const handleSave = async () => {
    setSaving(true);
    setError('');
    setSuccess('');
    try {
      await api.put(`/api/registrar/students/${studentId}/profile`, {
        preparatory_school: preparatorySchool,
        tin,
        region,
        kebele,
      });

      const paymentData = EC_YEARS.filter((y) => payments[y].amount.trim() !== '').map((y) => ({
        academic_year: y,
        amount_in_birr: Number(payments[y].amount) || 0,
        receipt_no: payments[y].receipt || null,
      }));

      if (paymentData.length > 0) {
        await api.put(`/api/registrar/students/${studentId}/historical-payments`, {
          payments: paymentData,
        });
      }

      setSuccess('Data saved successfully');
      onSaved?.();
    } catch (err: any) {
      setError(err.response?.data?.error || 'Failed to save data');
    } finally {
      setSaving(false);
    }
  };

  const handleGeneratePDF = async () => {
    try {
      // Re-fetch latest data before generating
      const [detailsRes, statementRes] = await Promise.all([
        api.get<{ success: boolean; student: Record<string, any> }>(
          `/api/registrar/students/${studentId}/details`
        ),
        api.get<{ success: boolean; statement: FinancialStatement }>(
          `/api/registrar/students/${studentId}/financial-statement?type=semester`
        ).catch(() => null),
      ]);

      const student = detailsRes.data.student;
      const stmt: FinancialStatement | null =
        statementRes?.data?.statement ||
        (statementRes?.data as any) ||
        financialStatement;

      // Use totalObligation from financial statement as the estimated cost
      const estimatedCost =
        stmt?.totalObligation ??
        student.debt_summary?.current_balance ??
        0;

      const docDefinition = generateCostSharingStatement({
        full_name: student.full_name,
        student_number: student.student_number,
        tin: student.tin || tin,
        date_of_birth: student.date_of_birth,
        department: student.department,
        enrollment_year: student.enrollment_year,
        preparatory_school: student.preparatory_school || preparatorySchool,
        region: student.region || region,
        kebele: student.kebele || kebele,
        campus: student.campus,
        tuition_share_percent: stmt?.tuitionSharePercent ?? student.tuition_share_percent ?? 15,
        estimated_cost: estimatedCost,
        phone: student.phone,
        email: student.email,
        historical_payments: student.historical_payments || [],
        total_paid: totalHistoricalPaid,
        advanced_payment: Number(student.pre_payment_amount || 0),
        receipt_no: student.historical_payments?.[0]?.receipt_no || '',
      });

      pdfMake
        .createPdf(docDefinition)
        .download(`HU_CostSharing_${student.student_number || studentId}.pdf`);

      // Log download for compliance
      try {
        await api.post(`/api/registrar/students/${studentId}/statement/log-download`);
      } catch (logErr) {
        console.warn('Failed to log statement download:', logErr);
      }
    } catch (err: any) {
      setError(err.response?.data?.error || 'Failed to generate PDF');
    }
  };

  // ── Read-only info row ──────────────────────────────────────────────────────
  const InfoRow = ({ label, value }: { label: string; value: string | number | null | undefined }) => (
    <Box sx={{ display: 'flex', gap: 1, py: 0.5 }}>
      <Typography variant="body2" fontWeight={700} sx={{ minWidth: 180, color: 'text.secondary' }}>
        {label}
      </Typography>
      <Typography variant="body2">{value ?? '—'}</Typography>
    </Box>
  );

  return (
    <Dialog open={open} onClose={onClose} maxWidth="md" fullWidth>
      <DialogTitle sx={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
        <Box>
          <Typography variant="h6" fontWeight={700}>
            Cost-Sharing Statement
          </Typography>
          <Typography variant="body2" color="text.secondary">
            {studentName}
          </Typography>
        </Box>
        <Chip
          label={`Historical Total: ${fmt(totalHistoricalPaid)} ETB`}
          color="primary"
          variant="outlined"
          sx={{ fontWeight: 700 }}
        />
      </DialogTitle>

      <DialogContent dividers>
        {loading ? (
          <Box sx={{ display: 'flex', justifyContent: 'center', py: 4 }}>
            <CircularProgress />
          </Box>
        ) : (
          <Stack spacing={2.5}>
            {error && <Alert severity="error">{error}</Alert>}
            {success && <Alert severity="success">{success}</Alert>}

            {/* ── Student Information (auto-filled, read-only) ── */}
            <Box>
              <Typography variant="subtitle2" fontWeight={700} sx={{ mb: 1 }}>
                Student Information (auto-filled)
              </Typography>
              <Paper variant="outlined" sx={{ p: 2, borderRadius: 2, bgcolor: '#f8fafc' }}>
                <Grid container spacing={0}>
                  <Grid item xs={12} sm={6}>
                    <InfoRow label="Full Name" value={studentData?.full_name} />
                    <InfoRow label="Student ID" value={studentData?.student_number} />
                    <InfoRow label="Email" value={studentData?.email} />
                    <InfoRow label="Phone" value={studentData?.phone} />
                    <InfoRow label="Date of Birth" value={studentData?.date_of_birth} />
                  </Grid>
                  <Grid item xs={12} sm={6}>
                    <InfoRow label="Department" value={studentData?.department} />
                    <InfoRow label="Campus" value={studentData?.campus} />
                    <InfoRow label="Enrollment Year" value={studentData?.enrollment_year} />
                    <InfoRow label="Enrollment Status" value={studentData?.enrollment_status} />
                    <InfoRow label="Payment Model" value={studentData?.payment_model} />
                  </Grid>
                </Grid>
              </Paper>
            </Box>

            {/* ── Financial Summary (auto-computed) ── */}
            {financialStatement && (
              <Box>
                <Typography variant="subtitle2" fontWeight={700} sx={{ mb: 1 }}>
                  Financial Summary (auto-computed from semester configuration)
                </Typography>
                <Paper variant="outlined" sx={{ p: 2, borderRadius: 2, bgcolor: '#f0f7ff' }}>
                  <Grid container spacing={0}>
                    <Grid item xs={12} sm={6}>
                      <InfoRow label="Academic Year" value={financialStatement.academicYear ?? '—'} />
                      <InfoRow label="Full Tuition Cost" value={`${fmt(financialStatement.tuitionFullCost)} ETB`} />
                      <InfoRow
                        label={`Tuition Share (${financialStatement.tuitionSharePercent}%)`}
                        value={`${fmt(financialStatement.tuitionStudentShare)} ETB`}
                      />
                      <InfoRow label="Boarding Cost" value={`${fmt(financialStatement.boardingCost)} ETB`} />
                    </Grid>
                    <Grid item xs={12} sm={6}>
                      <InfoRow label="Food (Monthly)" value={`${fmt(financialStatement.foodCostMonthly)} ETB`} />
                      <InfoRow label="Food (Annual × 10)" value={`${fmt(financialStatement.foodCostAnnual)} ETB`} />
                      <InfoRow
                        label="Total Annual Obligation"
                        value={`${fmt(financialStatement.totalObligation)} ETB`}
                      />
                      <InfoRow
                        label="Current Balance"
                        value={`${fmt(financialStatement.currentBalance)} ETB`}
                      />
                    </Grid>
                  </Grid>
                </Paper>
              </Box>
            )}

            <Divider />

            {/* ── Editable profile fields ── */}
            <Box>
              <Typography variant="subtitle2" fontWeight={700} sx={{ mb: 1 }}>
                Additional Fields for Statement
              </Typography>
              <Stack direction={{ xs: 'column', sm: 'row' }} spacing={2}>
                <TextField
                  label="Preparatory School (Field 7)"
                  fullWidth
                  size="small"
                  value={preparatorySchool}
                  onChange={(e) => setPreparatorySchool(e.target.value)}
                  placeholder="School where preparatory program was completed"
                />
                <TextField
                  label="TIN Number (Field 3)"
                  fullWidth
                  size="small"
                  value={tin}
                  onChange={(e) => setTin(e.target.value)}
                  placeholder="Tax Identification Number"
                />
              </Stack>
              <Stack direction={{ xs: 'column', sm: 'row' }} spacing={2} sx={{ mt: 2 }}>
                <TextField
                  label="Region"
                  fullWidth
                  size="small"
                  value={region}
                  onChange={(e) => setRegion(e.target.value)}
                  placeholder="Region"
                />
                <TextField
                  label="Kebele"
                  fullWidth
                  size="small"
                  value={kebele}
                  onChange={(e) => setKebele(e.target.value)}
                  placeholder="Kebele"
                />
              </Stack>
            </Box>

            <Divider />

            {/* ── Historical Payments Table ── */}
            <Box>
              <Typography variant="subtitle2" fontWeight={700} sx={{ mb: 1 }}>
                Historical Payments by Academic Year (EC)
              </Typography>
              <TableContainer component={Paper} variant="outlined" sx={{ borderRadius: 2 }}>
                <Table size="small">
                  <TableHead>
                    <TableRow sx={{ bgcolor: '#f5f7fa' }}>
                      <TableCell sx={{ fontWeight: 700, width: 100 }}>Year (EC)</TableCell>
                      <TableCell sx={{ fontWeight: 700 }}>Amount in Birr</TableCell>
                      <TableCell sx={{ fontWeight: 700 }}>Receipt No.</TableCell>
                    </TableRow>
                  </TableHead>
                  <TableBody>
                    {EC_YEARS.map((year) => (
                      <TableRow key={year} hover>
                        <TableCell sx={{ fontWeight: 600 }}>{year}</TableCell>
                        <TableCell>
                          <TextField
                            size="small"
                            type="number"
                            fullWidth
                            value={payments[year]?.amount || ''}
                            onChange={(e) => handlePaymentChange(year, 'amount', e.target.value)}
                            inputProps={{ min: 0, step: '0.01' }}
                            placeholder="0.00"
                            sx={{ '& .MuiInputBase-input': { py: 0.75 } }}
                          />
                        </TableCell>
                        <TableCell>
                          <TextField
                            size="small"
                            fullWidth
                            value={payments[year]?.receipt || ''}
                            onChange={(e) => handlePaymentChange(year, 'receipt', e.target.value)}
                            placeholder="Receipt #"
                            sx={{ '& .MuiInputBase-input': { py: 0.75 } }}
                          />
                        </TableCell>
                      </TableRow>
                    ))}
                    <TableRow sx={{ bgcolor: '#e8f5e9' }}>
                      <TableCell sx={{ fontWeight: 800 }}>Total</TableCell>
                      <TableCell sx={{ fontWeight: 800, color: 'success.main' }}>
                        {fmt(totalHistoricalPaid)} ETB
                      </TableCell>
                      <TableCell />
                    </TableRow>
                  </TableBody>
                </Table>
              </TableContainer>
            </Box>
          </Stack>
        )}
      </DialogContent>

      <DialogActions sx={{ px: 3, py: 2, gap: 1 }}>
        <Button onClick={onClose} disabled={saving}>
          Close
        </Button>
        <Button
          variant="outlined"
          startIcon={<SaveIcon />}
          onClick={handleSave}
          disabled={saving || loading}
        >
          {saving ? 'Saving…' : 'Save Data'}
        </Button>
        <Button
          variant="contained"
          startIcon={<DownloadIcon />}
          onClick={handleGeneratePDF}
          disabled={loading}
          color="primary"
        >
          Download PDF
        </Button>
      </DialogActions>
    </Dialog>
  );
}
