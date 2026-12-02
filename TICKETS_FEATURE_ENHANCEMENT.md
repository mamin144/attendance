# TICKETS FEATURE - COMPLETE ENHANCEMENT DOCUMENTATION

## Overview
The tickets feature has been completely enhanced to support role-based workflows with comprehensive department manager capabilities, IT team dashboard management, and employee ticket tracking.

---

## 🎯 User Roles & Permissions

### 1. **IT Team (Department = "IT")**
- **Can**: 
  - View ALL tickets from all departments
  - Update ticket status (Pending → In Progress → Resolved → Closed)
  - Assign tickets to themselves OR other IT members
  - Add technical notes/troubleshooting information
  - See dashboard with total, pending, in-progress, resolved, and unassigned counts
- **Cannot**:
  - Create tickets (they only resolve issues)
  - Edit reporter information
  - Delete tickets

### 2. **Department Managers**
- **Can**:
  - View ALL their department's tickets (tracking dashboard)
  - Assign tickets to their team members (managers/employees in their department)
  - Update ticket status
  - Add notes for their team
  - See statistics: total, pending, in-progress, resolved, assigned tickets
- **Cannot**:
  - View tickets from OTHER departments
  - Assign tickets outside their department
  - Modify tickets they didn't create

### 3. **Department Employees**
- **Can**:
  - Create support tickets (report issues)
  - View their own tickets
  - See who is working on their tickets
  - View status updates and IT team notes
- **Cannot**:
  - Edit tickets
  - Assign tickets
  - View other employees' tickets
  - Access IT management features

---

## 📁 File Structure

### **Core Files**

#### `tickets_service.dart` (Enhanced)
**New Methods:**
```dart
assignTicketToDepartmentMember({
  required String ticketId,
  required String assignedMemberId,
  required String assignedMemberName,
  required String managerDepartment,
  required TicketModel ticket,
})
```
- Assigns tickets only to members in the same department
- Validates department ownership
- Prevents assignment of closed tickets

```dart
getAvailableDepartmentMembers(String department) → Future<List<UserModel>>
```
- Returns all team members in a department who can be assigned tickets
- Filters by department and role (manager, employee)

```dart
getAvailableItMembers() → Future<List<UserModel>>
```
- Returns all IT team members available for ticket assignment

```dart
getTeamMembers(String department) → Alias for getAvailableDepartmentMembers()
```

```dart
assignTicketToTeamMember({
  required String ticketId,
  required String teamMemberId,
  required String teamMemberName,
})
```
- Manager-friendly wrapper for team member assignment

**Error Handling:**
- All methods include Firebase error mapping
- User-friendly error messages for network, permission, not-found, etc.

---

#### `tickets_state.dart` (Enhanced)
**New Fields:**
```dart
List<TicketModel> departmentTickets;        // Manager's team tickets (editable)
List<TicketModel> departmentReadOnlyTickets; // Manager's team tickets (read-only)
List<UserModel> availableAssignees;         // For dropdowns
```

**New Methods:**
```dart
getDepartmentStatistics() → ({
  int total,
  int pending,
  int inProgress,
  int resolved,
  int assigned,
})
```
- Statistics specifically for department tickets

```dart
getEmployeeStatistics() → ({
  int total,
  int pending,
  int completed,
})
```
- Statistics for employee's own tickets

```dart
getVisibleTickets(bool isITTeam, {bool isTracking = false}) → List<TicketModel>
```
- Enhanced to support tracking mode (read-only view for managers)

---

#### `tickets_cubit.dart` (Enhanced)
**New Methods:**
```dart
loadAvailableAssignees() → Future<void>
```
- Loads IT members for IT team OR team members for managers
- Emits available assignees to state

```dart
getTeamMembers() → Future<List<UserModel>>
```
- Wrapper for getting available team members

**Enhanced Error Handling:**
```dart
String _getFriendlyErrorMessage(dynamic error)
```
- Converts Firebase errors to user-friendly messages:
  - "Network error. Please check your internet connection."
  - "You don't have permission to access this resource."
  - "The requested ticket was not found."
  - "Service temporarily unavailable. Please try again."
  - "Request took too long. Please try again."

---

### **View Files**

#### `ticket_detail_view.dart` (Enhanced)
**New Features:**
- **Dual Assignment UI**: Shows different assignment options based on role
- **Available Assignees Dropdown**: Loads and displays team members/IT members
- **Dynamic Labels**: Changes between "IT Members" and "Team Members"
- **Async Loading**: `_loadAvailableAssignees()` in initState
- **Assignment Methods**:
  - `_assignToMe()`: Assigns to current user
  - `_assignToMember()`: Assigns to selected team member (Manager only)
- **Role-Based Actions**:
  - IT Team: Full management (status, assignment, notes)
  - Managers: Full management + restricted to their department
  - Employees: View only + see who's working on their ticket

**Error Handling:**
- Try-catch for loading assignees
- User-friendly error messages with SnackBars
- State management for loading state

---

#### `manager_department_tracking_view.dart` (NEW)
**Purpose**: Read-only tracking dashboard for department managers

**Features:**
- **Statistics Section**: Total, Pending, In Progress, Resolved, Assigned
- **Filter by Status**: All, Pending, In Progress, Resolved, Closed
- **Ticket List Views**:
  - Status icon with color coding
  - Reporter name and ticket title
  - Priority badge (High/Medium/Low)
  - Assignment status (👤 Name or ❌ Unassigned)
  - Quick tap to view details
- **Detail Dialog**: Opens ticket detail in modal for viewing

**Color Scheme:**
```
Pending   → Orange (#FFA500)
In Progress → Blue (#1976D2)
Resolved → Green (#4CAF50)
Closed → Grey (#757575)
Assigned → Purple (#9C27B0)
```

---

#### `employee_tickets_view.dart` (Existing - Compatible)
- Works with new structure
- Shows only employee's own tickets
- Create ticket form + ticket list with filters

---

#### `it_team_dashboard_view.dart` (Existing - Compatible)
- Shows all tickets
- IT-specific statistics and filters
- Enhanced with new UI components

---

## 🔄 Workflow Examples

### **Example 1: Employee Reports Issue**
```
1. Employee navigates to Employee Tickets View
2. Fills "Report Issue" form
3. Selects: Category (Hardware), Priority (High)
4. Ticket created with status: "Pending"
5. Employee sees: "Ticket #TK-00123 created successfully!"
```

### **Example 2: Manager Assigns to Team Member**
```
1. Manager views "Department Tracking Dashboard"
2. Sees: Total: 5, Pending: 2, In Progress: 1, Resolved: 1, Assigned: 4
3. Clicks unassigned ticket
4. Opens dropdown: "Select team member..."
5. Selects: "John Doe (Senior Developer)"
6. Clicks "Assign to Team Member"
7. Ticket status auto-updates: "Pending" → "In Progress"
8. John sees ticket assigned to him in his detail view
```

### **Example 3: IT Team Manages All Tickets**
```
1. IT member opens "IT Team Dashboard"
2. Sees: Total: 25, Pending: 8, In Progress: 10, Resolved: 6, Unassigned: 2
3. Filters: Status = "Unassigned"
4. Clicks ticket to view details
5. Updates status: "Pending" → "In Progress"
6. Can assign to any IT member
7. Adds technical notes: "Checked hardware, RAM is faulty"
8. Updates status: "In Progress" → "Resolved"
```

---

## 🛡️ Error Handling & Validation

### **At Service Level (tickets_service.dart)**
- Firebase error mapping to user-friendly messages
- Input validation for titles, descriptions (minimum length)
- Category and priority validation against constants
- Department validation for manager assignments
- Closed ticket prevention

### **At Cubit Level (tickets_cubit.dart)**
- Role-based permission checking
- Friendly error message conversion
- Loading state management
- Message auto-dismiss after 2-3 seconds

### **At UI Level (Views)**
- Try-catch for async operations
- Loading indicators during operations
- SnackBar notifications (success/error)
- Form validation before submission
- Disabled buttons when data loading

### **Error Message Examples**
```
✓ "Ticket #TK-00123 created successfully!"
✓ "Status updated to In Progress ✓"
✓ "Ticket assigned to John Doe ✓"
✓ "Notes added ✓"

✗ "Network error. Please check your internet connection."
✗ "You don't have permission to access this resource."
✗ "This ticket is from the Sales department (not your department)."
✗ "Cannot assign a closed ticket."
✗ "Service temporarily unavailable. Please try again in a moment."
```

---

## 📊 Data Models

### **TicketModel Fields**
```dart
- id: String                          // Firestore doc ID
- ticketNumber: String                // Human-readable: TK-00001
- reporterId: String                  // Employee who reported
- reporterName: String
- reporterDepartment: String          // Department filter key
- title: String
- description: String
- category: String                    // Hardware, Software, Network, Other
- priority: String                    // Low, Medium, High
- status: String                      // Pending, In Progress, Resolved, Closed
- createdAt: DateTime
- updatedAt: DateTime
- resolvedAt: DateTime?               // When marked resolved
- assignedToItMemberId: String?       // Who's working on it
- assignedToItMemberName: String?
- itNotes: String                     // Technical notes
- attachmentUrls: List<String>        // Future: file attachments
```

### **Helper Methods**
```dart
bool get isAssigned → Checks if assignedToItMemberId is not null
bool isAssignedTo(String userId) → Checks if assigned to specific user
TicketConstants.getNextStatus(status) → Returns next valid status
TicketConstants.isTerminalStatus(status) → Checks if Closed
```

---

## 🔧 Integration Points

### **With Shell/Navigation**
```dart
// In app shell, show different tabs based on role:
if (user.isITTeam) {
  show ITTeamDashboardView
} else if (user.isManager && user.department != 'IT') {
  show ManagerDepartmentTrackingView + ManagementTab
} else {
  show EmployeeTicketsView
}
```

### **With Theme/Colors**
- Uses existing app colors from `app_colors.dart`
- Badge colors: orange (pending), blue (in progress), green (resolved), grey (closed)
- Priority colors: red (high), orange (medium), grey (low)

### **With Auth**
- Current user role/department determines view access
- Permission validation at cubit level
- Automatic redirection if role doesn't have permission

---

## ✅ Testing Scenarios

### **Test 1: Employee Ticket Creation**
```
User: Employee (HR Department)
Action: Create ticket
Expected:
- Form validates input
- Ticket created with status "Pending"
- Success message shown
- Ticket appears in employee's list
```

### **Test 2: Manager Assignment**
```
User: Manager (Sales Department)
Action: Assign ticket to team member
Expected:
- Only Sales department members in dropdown
- Ticket status updates to "In Progress"
- Team member sees ticket assigned to them
- Success message: "Ticket assigned to [Name]"
```

### **Test 3: IT Dashboard**
```
User: IT Team Member
Action: View all tickets, update status
Expected:
- All department tickets visible
- Filter by status works
- Can assign to any IT member
- Can add technical notes
- Status progression: Pending → In Progress → Resolved → Closed
```

### **Test 4: Error Handling**
```
Scenario: Network error
Expected: "Network error. Please check your internet connection."

Scenario: Permission denied
Expected: "You don't have permission to access this resource."

Scenario: Assign ticket outside department
Expected: "You can only assign tickets from your own department."
```

---

## 📝 Notes

### **Important Validations**
- Department managers can ONLY assign tickets from their own department
- IT team can assign to any IT member
- Closed tickets cannot be reassigned
- Manager assignment auto-updates status: Pending → In Progress
- Only IT team OR manager can update status (not employees)

### **Future Enhancements**
- Batch export (CSV/PDF)
- Email notifications
- Attachment support
- Resolution time tracking (SLA)
- Escalation workflows
- Ticket search/advanced filters
- Analytics dashboard
- Queue management

### **Performance Considerations**
- Streams are optimized with client-side sorting/filtering
- No composite Firestore indexes required
- Pagination can be added if ticket volume increases
- Caching implemented via BLoC state

---

## 📞 Support

For issues or questions about the tickets feature implementation:
1. Check error messages in SnackBars
2. Review console logs (prefixed with ✅/❌/👁️)
3. Verify user role and department in Auth system
4. Check Firebase collection structure
5. Verify Firestore permissions and rules
