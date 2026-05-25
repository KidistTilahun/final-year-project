import { useEffect, useState } from "react";
import {
  Alert,
  Box,
  Button,
  FormControl,
  InputLabel,
  MenuItem,
  Paper,
  Select,
  Snackbar,
  Table,
  TableBody,
  TableCell,
  TableContainer,
  TableHead,
  TableRow,
  Typography,
  TextField,
} from "@mui/material";
import api from "../services/api";
import { useAuth } from "../contexts/AuthContext";

interface DepartmentStudent {
  student_id: number;
  student_number: string;
  full_name: string;
  email: string;
  department: string;
  campus: string;
  credits_registered: number | null;
  enrollment_status: string;
  withdrawal_requested_at: string | null;
  withdrawal_status?: string | null;
  department_withdrawal_approved?: boolean | null;
  department_clearance: string;
}

function getWithdrawalDecision(student: DepartmentStudent) {
  const withdrawalStatus = String(
    student.withdrawal_status || "",
  ).toLowerCase();
  const isApproved =
    student.department_withdrawal_approved === true ||
    withdrawalStatus === "academic_approved";
  const isRejected =
    student.department_withdrawal_approved === false ||
    withdrawalStatus === "department_rejected";

  return { isApproved, isRejected };
}

export default function DepartmentDashboard() {
  const { department: userDepartment, role } = useAuth();
  const [students, setStudents] = useState<DepartmentStudent[]>([]);
  const [department, setDepartment] = useState("");
  const [loading, setLoading] = useState(true);
  const [creditDrafts, setCreditDrafts] = useState<Record<number, string>>({});
  const [snackbar, setSnackbar] = useState<{
    open: boolean;
    message: string;
    severity: "success" | "error";
  }>({
    open: false,
    message: "",
    severity: "success",
  });

  const loadStudents = async () => {
    const dept = String(userDepartment || "").trim();
    if (!dept) {
      setStudents([]);
      setDepartment("");
      setLoading(false);
      return;
    }

    setLoading(true);
    try {
      const response = await api.get<{
        success: true;
        department: string;
        students: DepartmentStudent[];
      }>("/api/department/students", { params: { department: dept } });
      setStudents(response.data.students);
      setDepartment(response.data.department);
      setCreditDrafts(
        Object.fromEntries(
          response.data.students.map((student) => [
            student.student_id,
            student.credits_registered == null
              ? ""
              : String(student.credits_registered),
          ]),
        ),
      );
    } catch (error: unknown) {
      console.error("Failed to load department students:", error);
      const message =
        (error as { response?: { data?: { error?: string } } })?.response?.data
          ?.error || "Failed to load department students";
      setSnackbar({ open: true, message, severity: "error" });
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    if (!userDepartment) {
      setLoading(false);
      return;
    }

    loadStudents();

    const interval = setInterval(() => {
      loadStudents();
    }, 30000);

    return () => clearInterval(interval);
  }, [userDepartment, role]);

  const handleWithdrawalDecision = async (
    studentId: number,
    approved: boolean,
  ) => {
    try {
      await api.post(
        `/api/department/students/${studentId}/withdrawal/approve`,
        {
          approved,
        },
      );
      setSnackbar({
        open: true,
        message: approved ? "Withdrawal approved" : "Withdrawal rejected",
        severity: "success",
      });
      loadStudents();
    } catch (error: any) {
      console.error("Failed to process withdrawal decision:", error);
      setSnackbar({
        open: true,
        message:
          error?.response?.data?.error ||
          "Could not process withdrawal decision",
        severity: "error",
      });
    }
  };

  const updateDepartmentClearance = async (
    studentId: number,
    status: string,
  ) => {
    try {
      await api.put(`/api/department/students/${studentId}/clearance`, {
        department_clearance: status,
      });
      setSnackbar({
        open: true,
        message: "Department clearance updated",
        severity: "success",
      });
      loadStudents();
    } catch (error: any) {
      console.error("Failed to update department clearance:", error);
      setSnackbar({
        open: true,
        message:
          error?.response?.data?.error ||
          "Could not update department clearance",
        severity: "error",
      });
    }
  };

  const handleUpdateCredits = async (studentId: number, creditsStr: string) => {
    const credits = creditsStr === "" ? null : Number.parseInt(creditsStr, 10);

    if (credits !== null && (!Number.isFinite(credits) || credits < 0)) {
      setSnackbar({
        open: true,
        message: "Invalid credits value",
        severity: "error",
      });
      return;
    }

    try {
      await api.put(`/api/department/students/${studentId}/credits`, {
        credits_registered: credits,
        ...(role === "admin" && userDepartment
          ? { department: userDepartment }
          : {}),
      });
      setSnackbar({
        open: true,
        message: "Credits updated",
        severity: "success",
      });
      await loadStudents();
    } catch (err: any) {
      setSnackbar({
        open: true,
        message: err.response?.data?.error || "Failed to update credits",
        severity: "error",
      });
    }
  };

  return (
    <Box sx={{ p: { xs: 2, md: 3 } }}>
      <Typography variant="h4" sx={{ fontWeight: 800 }}>
        Department Head Dashboard
      </Typography>
      <Typography variant="body2" color="text.secondary" sx={{ mb: 2 }}>
        Department: {department || userDepartment || "Not assigned"}
      </Typography>

      {!userDepartment ? (
        <Alert severity="warning" sx={{ mb: 2 }}>
          Your account has no department assigned. Ask an admin to set the
          department on your user profile.
        </Alert>
      ) : null}

      {loading ? (
        <Alert severity="info">Loading department students...</Alert>
      ) : (
        <Paper
          elevation={0}
          sx={{
            border: "1px solid #e7ebf2",
            borderRadius: 3,
            overflow: "hidden",
          }}
        >
          <TableContainer>
            <Table size="small">
              <TableHead>
                <TableRow>
                  <TableCell>Student</TableCell>
                  <TableCell>Campus</TableCell>
                  <TableCell>Credits</TableCell>
                  <TableCell>Status</TableCell>
                  <TableCell>Dept. Clearance</TableCell>
                  <TableCell align="right">Actions</TableCell>
                </TableRow>
              </TableHead>
              <TableBody>
                {students.map((student) => (
                  <TableRow key={student.student_id} hover>
                    <TableCell>
                      <strong>{student.full_name}</strong>
                      <br />
                      <small>{student.email || student.student_number}</small>
                    </TableCell>
                    <TableCell>{student.campus || "-"}</TableCell>
                    <TableCell>
                      <TextField
                        size="small"
                        type="number"
                        value={creditDrafts[student.student_id] ?? ""}
                        onChange={(e) =>
                          setCreditDrafts((prev) => ({
                            ...prev,
                            [student.student_id]: e.target.value,
                          }))
                        }
                        onBlur={(e) =>
                          handleUpdateCredits(
                            student.student_id,
                            e.target.value,
                          )
                        }
                        sx={{ width: 80 }}
                      />
                    </TableCell>
                    <TableCell>
                      {(() => {
                        const { isApproved, isRejected } =
                          getWithdrawalDecision(student);

                        if (isApproved) return "Withdrawal Approved";
                        if (isRejected) return "Withdrawal Rejected";
                        if (student.withdrawal_requested_at)
                          return "Withdrawal Requested";
                        return student.enrollment_status || "-";
                      })()}
                    </TableCell>
                    <TableCell>
                      <FormControl size="small" sx={{ minWidth: 140 }}>
                        <InputLabel>Clearance</InputLabel>
                        <Select
                          value={String(
                            student.department_clearance || "PENDING",
                          ).toLowerCase()}
                          label="Clearance"
                          onChange={(event) =>
                            updateDepartmentClearance(
                              student.student_id,
                              event.target.value,
                            )
                          }
                        >
                          <MenuItem value="pending">Pending</MenuItem>
                          <MenuItem value="approved">Approved</MenuItem>
                          <MenuItem value="rejected">Rejected</MenuItem>
                        </Select>
                      </FormControl>
                    </TableCell>
                    <TableCell align="right">
                      {student.withdrawal_requested_at ? (
                        (() => {
                          const { isApproved, isRejected } =
                            getWithdrawalDecision(student);

                          return (
                            <>
                              <Button
                                size="small"
                                variant={isApproved ? "contained" : "text"}
                                color="success"
                                disabled={isRejected}
                                onClick={() =>
                                  handleWithdrawalDecision(
                                    student.student_id,
                                    true,
                                  )
                                }
                                sx={{ mr: 1 }}
                              >
                                {isApproved ? "Approved" : "Approve Withdrawal"}
                              </Button>
                              <Button
                                size="small"
                                variant="outlined"
                                color="error"
                                disabled={isApproved}
                                onClick={() =>
                                  handleWithdrawalDecision(
                                    student.student_id,
                                    false,
                                  )
                                }
                              >
                                {isRejected ? "Rejected" : "Reject Withdrawal"}
                              </Button>
                            </>
                          );
                        })()
                      ) : (
                        <Typography variant="caption" color="text.secondary">
                          No withdrawal request
                        </Typography>
                      )}
                    </TableCell>
                  </TableRow>
                ))}
                {students.length === 0 && (
                  <TableRow>
                    <TableCell colSpan={6} align="center">
                      No students found in this department.
                    </TableCell>
                  </TableRow>
                )}
              </TableBody>
            </Table>
          </TableContainer>
        </Paper>
      )}

      <Snackbar
        open={snackbar.open}
        autoHideDuration={3000}
        onClose={() => setSnackbar((prev) => ({ ...prev, open: false }))}
        anchorOrigin={{ vertical: "bottom", horizontal: "right" }}
      >
        <Alert severity={snackbar.severity} variant="filled">
          {snackbar.message}
        </Alert>
      </Snackbar>
    </Box>
  );
}
