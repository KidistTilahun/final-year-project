import { useState } from 'react';
import {
  Button,
  Dialog,
  DialogActions,
  DialogContent,
  DialogTitle,
  TextField,
  MenuItem,
  Alert,
  FormControl,
  InputLabel,
  Select,
  Box,
  Typography,
  IconButton,
  Tooltip,
} from '@mui/material';
import ContentCopyIcon from '@mui/icons-material/ContentCopy';
import CheckCircleOutlinedIcon from '@mui/icons-material/CheckCircleOutlined';
import api from '../services/api';
import { DEPARTMENTS } from '../constants/departments';

interface AddStudentModalProps {
  open: boolean;
  onClose: () => void;
  onStudentAdded: () => void;
}

interface CreatedStudent {
  full_name: string;
  email: string;
  student_number: string;
  passwordResetLink: string | null;
}

export default function AddStudentModal({ open, onClose, onStudentAdded }: AddStudentModalProps) {
  const [formData, setFormData] = useState({
    student_number: '',
    full_name: '',
    email: '',
    department: '',
    enrollment_year: '',
    campus: 'Main Campus',
    living_arrangement: 'On-Campus',
    enrollment_status: 'Active',
    payment_model: 'post_graduation',
    pre_payment_amount: '',
    pre_payment_date: '',
    preparatory_school: '',
  });
  const [error, setError] = useState('');
  const [loading, setLoading] = useState(false);
  const [createdStudent, setCreatedStudent] = useState<CreatedStudent | null>(null);
  const [copied, setCopied] = useState(false);

  const handleChange = (field: string, value: string) => {
    setFormData(prev => ({ ...prev, [field]: value }));
    if (error) setError('');
  };

  const validate = () => {
    if (!formData.student_number.trim()) return 'Student ID is required';
    if (!formData.full_name.trim()) return 'Full name is required';
    if (!formData.email.trim()) return 'Email is required';
    if (!/^\S+@\S+\.\S+$/.test(formData.email)) return 'Invalid email format';
    if (!formData.department.trim()) return 'Department is required';
    if (!formData.enrollment_year || isNaN(Number(formData.enrollment_year)))
      return 'Valid enrollment year is required';
    if (formData.payment_model !== 'post_graduation') {
      const amount = Number(formData.pre_payment_amount);
      if (!Number.isFinite(amount) || amount <= 0)
        return 'Pre-payment amount is required for pre-payment and hybrid students';
    }
    return '';
  };

  const handleSubmit = async () => {
    const validationError = validate();
    if (validationError) { setError(validationError); return; }

    setLoading(true);
    setError('');

    try {
      const res = await api.post<{
        success: boolean;
        student: { full_name: string; email: string; student_number: string };
        firebase: { status: string; reason: string | null; passwordResetLink: string | null };
      }>('/api/admin/students', {
        ...formData,
        enrollment_year: Number(formData.enrollment_year),
        pre_payment_amount:
          formData.payment_model === 'post_graduation' ? 0 : Number(formData.pre_payment_amount),
        pre_payment_date: formData.payment_model === 'post_graduation' ? null : formData.pre_payment_date || null,
        pre_payment_clearance: false,
        campus: formData.campus || 'Main Campus',
        preparatory_school: formData.preparatory_school || null,
      });

      onStudentAdded();
      setCreatedStudent({
        full_name: res.data.student.full_name,
        email: res.data.student.email,
        student_number: res.data.student.student_number,
        passwordResetLink: res.data.firebase?.passwordResetLink ?? null,
      });
    } catch (err: any) {
      console.error('Add student error:', err);
      setError(err.response?.data?.error || 'Failed to add student');
    } finally {
      setLoading(false);
    }
  };

  const handleCopyLink = () => {
    if (!createdStudent?.passwordResetLink) return;
    navigator.clipboard.writeText(createdStudent.passwordResetLink).then(() => {
      setCopied(true);
      setTimeout(() => setCopied(false), 2500);
    });
  };

  const handleClose = () => {
    setCreatedStudent(null);
    setCopied(false);
    setError('');
    setFormData({
      student_number: '',
      full_name: '',
      email: '',
      department: '',
      enrollment_year: '',
      campus: 'Main Campus',
      living_arrangement: 'On-Campus',
      enrollment_status: 'Active',
      payment_model: 'post_graduation',
      pre_payment_amount: '',
      pre_payment_date: '',
      preparatory_school: '',
    });
    onClose();
  };

  // ── Success screen ──────────────────────────────────────────────────────────
  if (createdStudent) {
    return (
      <Dialog open={open} onClose={handleClose} maxWidth="sm" fullWidth>
        <DialogTitle sx={{ display: 'flex', alignItems: 'center', gap: 1 }}>
          <CheckCircleOutlinedIcon color="success" />
          Student Created Successfully
        </DialogTitle>
        <DialogContent>
          <Alert severity="success" sx={{ mb: 2 }}>
            <strong>{createdStudent.full_name}</strong> ({createdStudent.student_number}) has been
            added. Their Firebase account is ready.
          </Alert>

          <Typography variant="body2" sx={{ mb: 1 }}>
            <strong>Email:</strong> {createdStudent.email}
          </Typography>

          {createdStudent.passwordResetLink ? (
            <Box sx={{ mt: 2 }}>
              <Typography variant="body2" fontWeight={700} sx={{ mb: 0.5 }}>
                Password Setup Link
              </Typography>
              <Typography variant="caption" color="text.secondary" sx={{ display: 'block', mb: 1 }}>
                Share this link with the student so they can set their own password. It expires after
                one use.
              </Typography>
              <Box
                sx={{
                  display: 'flex',
                  alignItems: 'center',
                  gap: 1,
                  p: 1.5,
                  bgcolor: '#f4f7fb',
                  borderRadius: 2,
                  border: '1px solid #e0e7ef',
                  wordBreak: 'break-all',
                }}
              >
                <Typography variant="caption" sx={{ flex: 1, fontFamily: 'monospace' }}>
                  {createdStudent.passwordResetLink}
                </Typography>
                <Tooltip title={copied ? 'Copied!' : 'Copy link'}>
                  <IconButton size="small" onClick={handleCopyLink}>
                    <ContentCopyIcon fontSize="small" color={copied ? 'success' : 'inherit'} />
                  </IconButton>
                </Tooltip>
              </Box>
              <Alert severity="warning" sx={{ mt: 1.5 }} icon={false}>
                The student must use this link to set their password before they can log in to the
                mobile app.
              </Alert>
            </Box>
          ) : (
            <Alert severity="info" sx={{ mt: 2 }}>
              No password reset link was generated (Firebase may not be configured). Ask the student
              to use "Forgot password?" on the login screen with their email.
            </Alert>
          )}
        </DialogContent>
        <DialogActions>
          <Button onClick={handleClose} variant="contained">Done</Button>
        </DialogActions>
      </Dialog>
    );
  }

  // ── Form ────────────────────────────────────────────────────────────────────
  return (
    <Dialog open={open} onClose={handleClose} maxWidth="sm" fullWidth>
      <DialogTitle>Add New Student</DialogTitle>
      <DialogContent>
        {error && <Alert severity="error" sx={{ mb: 2 }}>{error}</Alert>}

        <TextField
          autoFocus margin="dense" label="Student ID" fullWidth
          value={formData.student_number}
          onChange={(e) => handleChange('student_number', e.target.value)}
          disabled={loading}
        />
        <TextField
          margin="dense" label="Full Name" fullWidth
          value={formData.full_name}
          onChange={(e) => handleChange('full_name', e.target.value)}
          disabled={loading}
        />
        <TextField
          margin="dense" label="Email" type="email" fullWidth
          value={formData.email}
          onChange={(e) => handleChange('email', e.target.value)}
          disabled={loading}
        />
        <TextField
          select margin="dense" label="Department" fullWidth
          value={formData.department}
          onChange={(e) => handleChange('department', e.target.value)}
          disabled={loading}
        >
          {DEPARTMENTS.map((d) => <MenuItem key={d} value={d}>{d}</MenuItem>)}
        </TextField>
        <TextField
          select margin="dense" label="Campus" fullWidth
          value={formData.campus}
          onChange={(e) => handleChange('campus', e.target.value)}
          disabled={loading}
        >
          <MenuItem value="Main Campus">Main Campus</MenuItem>
          <MenuItem value="IoT Campus">IoT Campus</MenuItem>
        </TextField>
        <TextField
          margin="dense" label="Preparatory School" fullWidth
          value={formData.preparatory_school}
          onChange={(e) => handleChange('preparatory_school', e.target.value)}
          disabled={loading}
          placeholder="School where preparatory program was completed"
        />
        <TextField
          margin="dense" label="Enrollment Year" type="number" fullWidth
          value={formData.enrollment_year}
          onChange={(e) => handleChange('enrollment_year', e.target.value)}
          disabled={loading}
        />
        <TextField
          select margin="dense" label="Living Arrangement" fullWidth
          value={formData.living_arrangement}
          onChange={(e) => handleChange('living_arrangement', e.target.value)}
          disabled={loading}
        >
          <MenuItem value="On-Campus">On-Campus</MenuItem>
          <MenuItem value="Off-Campus">Off-Campus</MenuItem>
          <MenuItem value="With Family">With Family</MenuItem>
        </TextField>
        <TextField
          select margin="dense" label="Enrollment Status" fullWidth
          value={formData.enrollment_status}
          onChange={(e) => handleChange('enrollment_status', e.target.value)}
          disabled={loading}
        >
          <MenuItem value="Active">Active</MenuItem>
          <MenuItem value="Graduated">Graduated</MenuItem>
          <MenuItem value="Suspended">Suspended</MenuItem>
          <MenuItem value="Withdrawn">Withdrawn</MenuItem>
        </TextField>
        <FormControl fullWidth margin="dense">
          <InputLabel>Payment Model</InputLabel>
          <Select
            value={formData.payment_model}
            label="Payment Model"
            onChange={(e) =>
              setFormData((prev) => ({
                ...prev,
                payment_model: String(e.target.value),
                pre_payment_amount: String(e.target.value) === 'post_graduation' ? '' : prev.pre_payment_amount,
                pre_payment_date: String(e.target.value) === 'post_graduation' ? '' : prev.pre_payment_date,
              }))
            }
            disabled={loading}
          >
            <MenuItem value="post_graduation">Post-Graduation (Standard)</MenuItem>
            <MenuItem value="pre_payment">Pre-Payment (Full Upfront)</MenuItem>
            <MenuItem value="hybrid">Hybrid (Partial Upfront)</MenuItem>
          </Select>
        </FormControl>
        {formData.payment_model !== 'post_graduation' && (
          <>
            <TextField
              margin="dense" label="Pre-Payment Amount (ETB)" type="number" fullWidth
              value={formData.pre_payment_amount}
              onChange={(e) => handleChange('pre_payment_amount', e.target.value)}
              disabled={loading}
              inputProps={{ min: 0, step: '0.01' }}
            />
            <TextField
              margin="dense" label="Pre-Payment Date" type="date" fullWidth
              value={formData.pre_payment_date}
              onChange={(e) => handleChange('pre_payment_date', e.target.value)}
              disabled={loading}
              InputLabelProps={{ shrink: true }}
            />
          </>
        )}
      </DialogContent>
      <DialogActions>
        <Button onClick={handleClose} disabled={loading}>Cancel</Button>
        <Button onClick={handleSubmit} variant="contained" disabled={loading}>
          {loading ? 'Creating...' : 'Create Student'}
        </Button>
      </DialogActions>
    </Dialog>
  );
}
