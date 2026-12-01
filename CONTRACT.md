# Daybook shared contract
Money is safe integer minor units. Dates YYYY-MM-DD in user timezone. UUID string IDs, records id/version/createdAt/updatedAt. API root /api/v1.
Auth POST /auth/register {name,email,password}, /auth/login {email,password} => {accessToken,refreshToken,user}; /auth/refresh {refreshToken} rotates; /auth/forgot-password {email}; /auth/reset-password {token,password}; /auth/logout {refreshToken}. GET/PATCH /profile (name), DELETE /profile {password}.
GET /snapshot => {data:{user,preferences,tasks,expenses,income,categories,budgets,savingsGoals,savingsContributions,notifications,dailyReviews},serverTime}. GET /expenses supports page,limit,from,to,categoryId,search,minAmountMinor,maxAmountMinor => {items,total,page,limit}.
POST /sync {commands:[{id,type,recordId,payload,baseVersion}]} => {results:[{id,status:'applied'|'duplicate'|'conflict'|'error',message?}]}. Commands sequential, transactional individually. idempotency command id scoped to user. Updates require version; create baseVersion 0. Do not overwrite conflicts.
Commands: task.upsert/delete/complete; expense.upsert/delete; income.upsert/delete; category.upsert/delete; budget.upsert/delete; goal.upsert/delete; contribution.upsert/delete; notification.read/dismiss; dailyReview.upsert; preferences.update.
task.complete payload {action:'expense'|'no_expense'|'later'|'reopen',expense?:{id,title,amountMinor,categoryId,expenseDate,expenseTime,notes,expenseClassification}}. Nonspending uses no_expense. Retain existing linked expenses.
preferences: id,version,currency (INR),timezone (Asia/Kolkata),openingBalanceMinor,expectedMonthlyIncomeMinor,monthlySavingsTargetMinor,reminderTime ('20:00'),notificationsEnabled,theme ('system'|'light'|'dark').
task: title,description,scheduledDate,scheduledTime,categoryId,priority ('low'|'medium'|'high'),involvesExpense,plannedAmountMinor,taskStatus ('pending'|'completed'),expenseStatus ('not_applicable'|'awaiting'|'recorded'|'no_expense'|'pending'),recurrence ('none'|'daily'|'weekly'|'monthly'),reminderTime,completedAt. Actual derived from expenses.
expense: taskId nullable,title,amountMinor (>0),categoryId,expenseDate,expenseTime,notes,expenseClassification ('essential'|'non_essential'|'unclassified'),clientRecordId (=id).
income: title,amountMinor (>0),incomeDate,notes.
category: name.
budget: period ('daily'|'weekly'|'monthly'|'category'),amountMinor,categoryId nullable,startDate (period start).
savingsGoal: name,targetAmountMinor,targetDate nullable.
savingsContribution: goalId,amountMinor (>0),kind ('contribution'|'withdrawal'),contributionDate,notes.
notification: kind ('missing_expense'|'budget'|'daily_review'|'recurring'|'savings'),title,body,taskId nullable,readAt nullable,resolvedAt nullable,dismissedAt nullable,dedupeKey.
dailyReview: date,confirmed,snoozedUntil nullable.
GET /analytics?from=&to=; GET /recommendations; GET /plans?period=weekly|monthly; GET /reports?format=csv|pdf&from=&to=; GET /export all personal JSON. POST /maintenance and snapshot invoke idempotent recurring/reminder generation.
Flutter lib/data/app_controller.dart: appProvider = ChangeNotifierProvider<AppController>. Fields bool initialized,busy,isOnline; String? error; Map<String,dynamic>? user; Map<String,dynamic> preferences; List<Map<String,dynamic>> records(String collection); int get pendingCount; int get conflictCount; bool get authenticated; String get syncLabel.
Methods Future<void> initialize(),login(String email,String password),register(String name,String email,String password),logout(),refresh(),submit(String type,{String? recordId,Map<String,dynamic>? payload,int? baseVersion}),updateProfile(String name),deleteAccount(String password),forgotPassword(String email),resetPassword(String token,String password),retryConflicts(),discardConflict(String commandId); Future<dynamic> getRemote(String path); Future<List<int>> download(String path).
Persist commands before optimistic local mutations, replay queued ops on snapshot. Expose conflicts; never silently overwrite. API_BASE_URL dart-define default http://localhost:4000/api/v1.
UI agent owns main.dart and lib/ui/**. Data agent owns lib/data/**, pubspec.yaml, platform setup, data/offline tests. Root owns backend src/analytics.js and its tests. Backend agent owns remaining backend.
Pure analytics exports buildAnalytics(data,{from,to,today}),buildRecommendations(data,{today}),buildPlan(data,{today,period}); data matches snapshot; plain JSON output.
