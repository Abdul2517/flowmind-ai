// Mirrors backend/app/schemas/*.py response shapes. Kept as plain types (not
// generated) since the API surface is small enough that hand-matching is
// faster than wiring an OpenAPI codegen step for this project's size —
// worth revisiting with openapi-typescript if the schema grows significantly.

export type UserRole = 'admin' | 'manager' | 'employee' | 'viewer';

export interface User {
  id: string;
  email: string;
  full_name: string;
  role: UserRole;
  organization_id: string;
  is_active: boolean;
  is_verified: boolean;
  created_at: string;
}

export interface TokenResponse {
  access_token: string;
  refresh_token: string;
  token_type: string;
}

export interface Template {
  id: string;
  slug: string;
  name: string;
  description: string;
  category: string;
  icon: string;
  default_nodes: Array<Record<string, unknown>>;
  created_at: string;
}

export type WorkflowStatus = 'draft' | 'active' | 'paused' | 'archived';

export interface WorkflowListItem {
  id: string;
  name: string;
  status: WorkflowStatus;
  template_id: string | null;
  created_at: string;
  updated_at: string;
}

export interface WorkflowNode {
  id: string;
  node_type: string;
  label: string;
  order_index: number;
  position_x: number;
  position_y: number;
  config: Record<string, unknown>;
}

export interface Workflow extends WorkflowListItem {
  organization_id: string;
  description: string | null;
  nodes: WorkflowNode[];
}

export type ExecutionStatus = 'pending' | 'running' | 'success' | 'failed' | 'cancelled';

export interface Execution {
  id: string;
  workflow_id: string;
  status: ExecutionStatus;
  triggered_by: string;
  started_at: string | null;
  completed_at: string | null;
  duration_ms: number | null;
  error_message: string | null;
  created_at: string;
}

export interface ExecutionLog {
  id: string;
  node_type: string;
  status: ExecutionStatus;
  output_data: Record<string, unknown> | null;
  error_message: string | null;
  duration_ms: number | null;
}

export interface ExecutionDetail extends Execution {
  logs: ExecutionLog[];
}

export interface Member {
  id: string;
  email: string;
  full_name: string;
  role: UserRole;
  is_active: boolean;
  is_verified: boolean;
  created_at: string;
}

