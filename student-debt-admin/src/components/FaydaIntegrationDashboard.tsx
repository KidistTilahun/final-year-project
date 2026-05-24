import { useEffect, useState } from 'react';
import {
  Alert,
  Box,
  Button,
  Chip,
  CircularProgress,
  Divider,
  Paper,
  Snackbar,
  Stack,
  Table,
  TableBody,
  TableCell,
  TableContainer,
  TableHead,
  TableRow,
  TextField,
  Typography,
} from '@mui/material';
import HubIcon from '@mui/icons-material/Hub';
import SyncIcon from '@mui/icons-material/Sync';
import SaveIcon from '@mui/icons-material/Save';
import api from '../services/api';

interface FaydaConfig {
  id: number;
  api_endpoint: string;
  institution_code: string;
  last_sync: string | null;
}

const DEFAULT_CONFIG: FaydaConfig = {
  id: 0,
  api_endpoint: 'https://fayda.moe.gov.et/api/v1',
  institution_code: 'HU001',
  last_sync: null,
};

export default function FaydaIntegrationDashboard() {
  const [config, setConfig] = useState<FaydaConfig>(DEFAULT_CONFIG);
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [syncing, setSyncing] = useState(false);
  // true = config exists in DB; false = not yet saved (new setup)
  const [configExists, setConfigExists] = useState(false);
  const [snackbar, setSnackbar] = useState<{
    open: boolean;
    message: string;
    severity: 'success' | 'error' | 'info';
  }>({ open: false, message: '', severity: 'success' });

  const showSnack = (message: string, severity: 'success' | 'error' | 'info' = 'success') =>
    setSnackbar({ open: true, message, severity });

  const loadConfig = async () => {
    setLoading(true);
    try {
      const res = await api.get<{ success: true; config: FaydaConfig }>('/api/admin/fayda/config');
      setConfig(res.data.config);
      setConfigExists(true);
    } catch (err: any) {
      if (err?.response?.status === 404) {
        // No config row yet — show the default form so admin can save one
        setConfig(DEFAULT_CONFIG);
        setConfigExists(false);
      } else {
        console.error('Failed to load Fayda config', err);
        showSnack(
          err?.response?.data?.error || 'Failed to load configuration. Check server logs.',
          'error'
        );
      }
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    loadConfig();
  }, []); // eslint-disable-line react-hooks/exhaustive-deps

  const handleSave = async () => {
    if (!config.api_endpoint.trim() || !config.institution_code.trim()) {
      showSnack('API endpoint and institution code are required', 'error');
      return;
    }
    setSaving(true);
    try {
      await api.put('/api/admin/fayda/config', {
        api_endpoint: config.api_endpoint.trim(),
        institution_code: config.institution_code.trim(),
      });
      showSnack('Configuration saved successfully');
      await loadConfig();
    } catch (err: any) {
      showSnack(err?.response?.data?.error || 'Save failed', 'error');
    } finally {
      setSaving(false);
    }
  };

  const handleSync = async () => {
    setSyncing(true);
    try {
      const res = await api.post<{ message?: string; details?: Record<string, unknown> }>(
        '/api/admin/fayda/sync'
      );
      showSnack(`Sync completed — ${res.data?.message || 'Success'}`);
      await loadConfig();
    } catch (err: any) {
      showSnack(err?.response?.data?.error || 'Sync failed', 'error');
    } finally {
      setSyncing(false);
    }
  };

  return (
    <Box sx={{ p: { xs: 2, md: 3 }, maxWidth: 900 }}>
      {/* Header */}
      <Stack direction="row" alignItems="center" spacing={1.5} sx={{ mb: 0.5 }}>
        <HubIcon sx={{ color: '#2563eb', fontSize: 32 }} />
        <Box>
          <Typography variant="h4" fontWeight={800}>
            Fayda Integration
          </Typography>
          <Typography variant="body2" color="text.secondary">
            National ID verification — Ministry of Education API
          </Typography>
        </Box>
      </Stack>

      <Divider sx={{ my: 2.5 }} />

      {loading ? (
        <Box sx={{ display: 'flex', alignItems: 'center', gap: 2, py: 4 }}>
          <CircularProgress size={24} />
          <Typography color="text.secondary">Loading Fayda configuration…</Typography>
        </Box>
      ) : (
        <>
          {/* Not-yet-configured notice */}
          {!configExists && (
            <Alert severity="info" sx={{ mb: 2.5 }}>
              No Fayda configuration found. Fill in the fields below and click{' '}
              <strong>Save Configuration</strong> to set it up.
            </Alert>
          )}

          {/* Config form */}
          <Paper
            elevation={0}
            sx={{ p: 3, mb: 3, border: '1px solid #e7ebf2', borderRadius: 3 }}
          >
            <Typography variant="subtitle1" fontWeight={700} sx={{ mb: 2 }}>
              API Settings
            </Typography>

            <Stack spacing={2}>
              <TextField
                fullWidth
                label="Fayda API Endpoint"
                value={config.api_endpoint}
                onChange={(e) => setConfig((prev) => ({ ...prev, api_endpoint: e.target.value }))}
                placeholder="https://fayda.moe.gov.et/api/v1"
                size="small"
              />
              <TextField
                fullWidth
                label="Institution Code"
                value={config.institution_code}
                onChange={(e) =>
                  setConfig((prev) => ({ ...prev, institution_code: e.target.value }))
                }
                placeholder="HU001"
                helperText="Hawassa University institution code assigned by the Ministry of Education"
                size="small"
              />
            </Stack>

            <Stack direction="row" spacing={1.5} sx={{ mt: 2.5 }} alignItems="center">
              <Button
                variant="contained"
                startIcon={saving ? <CircularProgress size={16} color="inherit" /> : <SaveIcon />}
                onClick={handleSave}
                disabled={saving || syncing}
              >
                {saving ? 'Saving…' : 'Save Configuration'}
              </Button>

              <Button
                variant="outlined"
                startIcon={syncing ? <CircularProgress size={16} /> : <SyncIcon />}
                onClick={handleSync}
                disabled={
                  saving ||
                  syncing ||
                  !config.api_endpoint.trim() ||
                  !config.institution_code.trim()
                }
              >
                {syncing ? 'Syncing…' : 'Sync Now'}
              </Button>

              {config.last_sync && (
                <Chip
                  label={`Last sync: ${new Date(config.last_sync).toLocaleString('en-ET')}`}
                  size="small"
                  color="success"
                  variant="outlined"
                />
              )}
            </Stack>
          </Paper>

          {/* Sync status table */}
          <Paper elevation={0} sx={{ border: '1px solid #e7ebf2', borderRadius: 3 }}>
            <Box sx={{ px: 2.5, pt: 2, pb: 1 }}>
              <Typography variant="subtitle1" fontWeight={700}>
                Data Sync Status
              </Typography>
            </Box>
            <TableContainer>
              <Table size="small">
                <TableHead>
                  <TableRow sx={{ bgcolor: '#f7f9fc' }}>
                    <TableCell sx={{ fontWeight: 700 }}>Data Type</TableCell>
                    <TableCell sx={{ fontWeight: 700 }}>Status</TableCell>
                    <TableCell sx={{ fontWeight: 700 }}>Last Sync</TableCell>
                    <TableCell sx={{ fontWeight: 700 }}>Frequency</TableCell>
                  </TableRow>
                </TableHead>
                <TableBody>
                  {[
                    { type: 'Students', frequency: 'On demand' },
                    { type: 'Debt Balances', frequency: 'Real-time' },
                    { type: 'Payments', frequency: 'On approval' },
                  ].map((row) => (
                    <TableRow key={row.type} hover>
                      <TableCell>{row.type}</TableCell>
                      <TableCell>
                        <Chip
                          label={configExists ? 'Configured' : 'Not configured'}
                          size="small"
                          color={configExists ? 'success' : 'default'}
                          variant="outlined"
                        />
                      </TableCell>
                      <TableCell>
                        {config.last_sync
                          ? new Date(config.last_sync).toLocaleString('en-ET')
                          : '—'}
                      </TableCell>
                      <TableCell sx={{ color: 'text.secondary' }}>{row.frequency}</TableCell>
                    </TableRow>
                  ))}
                </TableBody>
              </Table>
            </TableContainer>
          </Paper>
        </>
      )}

      <Snackbar
        open={snackbar.open}
        autoHideDuration={4000}
        onClose={() => setSnackbar((prev) => ({ ...prev, open: false }))}
        anchorOrigin={{ vertical: 'bottom', horizontal: 'right' }}
      >
        <Alert severity={snackbar.severity} onClose={() => setSnackbar((prev) => ({ ...prev, open: false }))}>
          {snackbar.message}
        </Alert>
      </Snackbar>
    </Box>
  );
}
