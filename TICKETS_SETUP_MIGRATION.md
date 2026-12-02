# TICKETS FEATURE - SETUP & MIGRATION GUIDE

## ✅ Changes Completed

### **Service Layer (tickets_service.dart)**
✅ Added `assignTicketToDepartmentMember()` - for manager assignment with department validation
✅ Added `getAvailableDepartmentMembers()` - get team members in department
✅ Added `getAvailableItMembers()` - get IT team members
✅ Added `getTeamMembers()` - alias method for compatibility
✅ Added `assignTicketToTeamMember()` - manager-friendly assignment wrapper
✅ Enhanced Firebase error mapping for all methods

### **State Management (tickets_state.dart)**
✅ Added `departmentTickets` field - for manager management mode
✅ Added `departmentReadOnlyTickets` field - for manager tracking mode
✅ Added `availableAssignees` field - List<UserModel> for dropdowns
✅ Added `getDepartmentStatistics()` - stats for department tickets
✅ Added `getEmployeeStatistics()` - stats for employee's own tickets
✅ Enhanced `getVisibleTickets()` - support for tracking mode

### **Cubit (tickets_cubit.dart)**
✅ Added `_getFriendlyErrorMessage()` - convert Firebase errors to user-friendly messages
✅ Updated all error handling to use friendly messages
✅ Added `loadAvailableAssignees()` - load IT/team members async
✅ Enhanced `assignTicketToTeamMember()` - with better error handling
✅ All methods now use friendly error messages

### **Views**
✅ Enhanced `ticket_detail_view.dart`:
  - Added assignee loading in initState
  - Added assignment dropdown showing available team members
  - Added `_assignToMember()` method for manager assignment
  - Role-based UI showing different options for IT vs Manager vs Employee
  - Department validation in UI

✅ Created `manager_department_tracking_view.dart` (NEW):
  - Read-only tracking dashboard for managers
  - Statistics: Total, Pending, In Progress, Resolved, Assigned
  - Ticket list with status icons and assignment info
  - Filter by status
  - Click to view details in modal

---

## 🚀 How to Use (Integration)

### **For IT Teams**
1. Users with `department = "IT"` and `role = "manager"` or employee
2. Navigate to IT Team Dashboard
3. View all tickets from all departments
4. Assign to yourself or other IT members
5. Update status through workflow
6. Add technical notes

### **For Department Managers**
1. User must have `role = "manager"` and `department = "Sales"` (or any non-IT)
2. Two options:
   - **Management View**: Edit/assign tickets (ITTeamDashboardView)
   - **Tracking View**: View-only dashboard (ManagerDepartmentTrackingView)
3. Can only assign to team members in their department
4. Can update status for department tickets
5. Add team notes for tickets

### **For Employees**
1. User with `role = "employee"`
2. Navigate to Employee Tickets
3. Create new ticket (report issue)
4. View own tickets
5. See status updates and who's working on them

---

## 📋 Router Setup (if using routes)

Add to your route configuration:

```dart
// In app_router.dart, add these routes:

case RouteName.managerDepartmentTracking:
  if (userModel ?.isManager ?? false) {
    return MaterialPageRoute(
      builder: (_) => ManagerDepartmentTrackingView(user: userModel!),
    );
  }
  return _errorRoute();

case RouteName.employeeTickets:
  return MaterialPageRoute(
    builder: (_) => EmployeeTicketsView(user: userModel!),
  );

case RouteName.itDashboard:
  if (userModel?.isITTeam ?? false) {
    return MaterialPageRoute(
      builder: (_) => ITTeamDashboardView(user: userModel!),
    );
  }
  return _errorRoute();
```

Add to `route_name.dart`:
```dart
static const String managerDepartmentTracking = '/manager-tickets-tracking';
static const String employeeTickets = '/employee-tickets';
static const String itDashboard = '/it-dashboard';
```

---

## 🧪 Testing Checklist

### **Test User Setup** (Firebase Console)
Create test users:
```
1. Employee (HR Dept):
   - uid: emp001
   - role: "employee"
   - department: "HR"
   - name: "John Employee"

2. Manager (Sales Dept):
   - uid: mgr001
   - role: "manager"
   - department: "Sales"
   - name: "Jane Manager"

3. IT Staff:
   - uid: it001
   - role: "manager"
   - department: "IT"
   - name: "Mike IT"

4. IT Staff 2:
   - uid: it002
   - role: "employee"
   - department: "IT"
   - name: "Sarah IT"
```

### **Test Flows**

#### **Flow 1: Employee Creates Ticket**
- [ ] Login as emp001 (John Employee)
- [ ] Tap "Employee Tickets" tab
- [ ] Fill form: Title, Description, Category, Priority
- [ ] Submit → Success message with ticket number
- [ ] Ticket appears in list with "Pending" status

#### **Flow 2: Manager Assigns Ticket**
- [ ] Login as mgr001 (Jane Manager)
- [ ] Tap "Department Tracking" (or management view)
- [ ] Count shows: Total: 1, Pending: 1
- [ ] Click on pending ticket
- [ ] Detail modal opens
- [ ] Assignment dropdown shows "Assign to Team Member"
- [ ] Dropdown contains other Sales dept members
- [ ] Select teammate, click "Assign to Team Member"
- [ ] Success: "Ticket assigned to [Name]"
- [ ] Status auto-changes to "In Progress"

#### **Flow 3: IT Team Manages**
- [ ] Login as it001 (Mike IT)
- [ ] Tap "IT Dashboard"
- [ ] Stats show all tickets from ALL departments
- [ ] Filter by status
- [ ] Click ticket → detail opens
- [ ] Can update status
- [ ] Can assign to IT member (Sarah IT)
- [ ] Can add IT notes

#### **Flow 4: Error Handling - Network**
- [ ] Disconnect internet
- [ ] Try to create ticket
- [ ] Error: "Network error. Please check your internet connection."

#### **Flow 5: Error Handling - Permission**
- [ ] Login as emp001 (Employee)
- [ ] Try to access IT Dashboard directly (via deep link)
- [ ] Error OR redirect to employee view

#### **Flow 6: Error Handling - Outside Department**
- [ ] Login as mgr001 (Sales Manager)
- [ ] Open ticket from HR department
- [ ] Try to assign to HR team member
- [ ] Error: "You can only assign tickets from your own department"

---

## 📱 UI Components Used

✅ **From Core Widgets**
- CustomElevatedButton (standard buttons)
- Standard Material Design inputs
- AppBar, Scaffold, Card, ListTile
- SnackBar for notifications

✅ **Colors (existing app)**
- Primary blue, accent colors
- Orange (pending), Green (resolved), Blue (in progress), Grey (closed)
- Purple for "assigned" status

✅ **Icons**
- Icons.schedule (pending)
- Icons.work (in progress)
- Icons.check_circle (resolved)
- Icons.done_all (closed)
- Icons.person_add (assignment)
- Icons.arrow_forward_ios (navigation)

---

## 🔍 Debugging Tips

### **Enable Debug Logging**
All cubit and service methods print debug info:
- ✅ Success: "✅ Ticket created: TK-00123"
- ❌ Error: "❌ CREATE TICKET ERROR: [details]"
- 👁️ Stream: "👁️ Setting up employee ticket stream"

### **Check User State**
```dart
print('Role: ${currentUser.role}');
print('Department: ${currentUser.department}');
print('isITTeam: ${currentUser.isITTeam}');
print('isManager: ${currentUser.isManager}');
```

### **Monitor State Changes**
```dart
BlocListener<TicketsCubit, TicketsState>(
  listener: (context, state) {
    print('Status: ${state.status}');
    print('Error: ${state.errorMessage}');
    print('Success: ${state.successMessage}');
  },
)
```

### **Common Issues & Solutions**

| Issue | Solution |
|-------|----------|
| "No IT members available" | Verify users have `department: "IT"` |
| Dropdown empty | Call `loadAvailableAssignees()` in initState |
| Can't assign ticket | Check user role (manager) and department match |
| "Closed tickets" error | Verify status validation in service |
| Slow loading | Check Firestore query - may need indexes |
| Permission denied | Check Firestore rules + user authentication |

---

## 📚 API Reference

### **Key Service Methods**

```dart
// Get team members for assignment
Future<List<UserModel>> getTeamMembers(String department)

// Get IT members for assignment
Future<List<UserModel>> getAvailableItMembers()

// Assign to team member (Manager)
Future<void> assignTicketToTeamMember({
  required String ticketId,
  required String teamMemberId,
  required String teamMemberName,
})

// Update ticket status
Future<void> updateTicketStatus({
  required String ticketId,
  required String newStatus,
})
```

### **Key Cubit Methods**

```dart
// Load available assignees
Future<void> loadAvailableAssignees()

// Get team members
Future<List<UserModel>> getTeamMembers()

// Assign to team member
Future<void> assignTicketToTeamMember({
  required String ticketId,
  required String teamMemberId,
  required String teamMemberName,
})

// Update status
Future<void> updateTicketStatus({
  required String ticketId,
  required String newStatus,
})

// Add notes
Future<void> addITNotes({
  required String ticketId,
  required String notes,
})

// Create ticket
Future<void> createTicket({
  required String title,
  required String description,
  required String category,
  required String priority,
})
```

---

## 🎯 Next Steps

1. **Test All Flows**: Run through testing checklist above
2. **Deploy**: Push changes to Firebase
3. **Monitor**: Check error messages and logs
4. **Iterate**: Gather user feedback and improve
5. **Expand**: Add features from "Future Enhancements"

---

## 📞 Need Help?

Refer to:
- `TICKETS_FEATURE_ENHANCEMENT.md` - Detailed feature docs
- Console logs (search for ✅/❌/👁️ prefixes)
- Error messages in SnackBars are user-friendly
- Check Firestore rules and collection structure
- Verify user roles and departments in Auth system
