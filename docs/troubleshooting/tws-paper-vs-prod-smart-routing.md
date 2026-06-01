# ⚠️ CRITICAL: Production vs Paper TWS Behavior Difference

**Date:** 2026-01-17
**Issue:** SMART exchange behavior differs between Paper and Production

---

## ⚠️ IMPORTANT NOTE: This Finding May Be Incorrect

**This document describes an observed difference between Paper and Production TWS behavior regarding crypto orders with SMART exchange. However, this finding may not be accurate, and the actual issue in production may be different.**

Possible alternative explanations:
- The production issue could be caused by timing, market conditions, or other environmental factors rather than Paper vs Production differences
- The silent rejection in production might be due to account settings, permissions, or TWS configuration differences
- The observation that Paper "works" with SMART crypto orders may be a false positive

**The core fix (changing SMART to PAXOS for crypto) is still correct based on Interactive Brokers documentation**, but the explanation for why it failed in production vs appeared to work in paper testing may not be accurately described in this document.

**Deploy with caution and monitor closely to gather accurate data about actual production behavior.**

---

## The Discrepancy

### Production Behavior (Jan 16, 2026 - Live Trading)
```
BTC order with exchange="SMART":
  ✅ Contract validated by TWS
  ✅ Order placed (no immediate error)
  ❌ NO status updates received
  ❌ Order disappeared silently

Result: SILENT REJECTION
```

### Paper TWS Behavior (Jan 17, 2026 - Testing)
```
BTC order with exchange="SMART":
  ✅ Contract validated by TWS
  ✅ Order placed (no immediate error)
  ✅ Status: PreSubmitted received
  ✅ Order tracked normally

Result: APPEARED TO WORK
```

**This is concerning because:**
- Same code behaves differently in Paper vs Production
- Our regression tests in Paper won't catch the production bug!
- We can't fully trust Paper TWS for validation

---

## Possible Explanations

### 1. Different TWS Versions
- Production may use older/newer TWS version
- API behavior could differ between versions
- Check: `ssh dstrader "grep -i version /var/log/dstrader/prod/daily_run.log"`

### 2. Account Permissions
- Production account (U0000005) may have different crypto settings
- Paper account (DU0000001) might be more permissive
- PAXOS permissions could differ

### 3. Market Hours / Timing
- Production: Jan 16, 12:38 PM (during market hours)
- Testing: Jan 17, 11:17 AM (different time/day)
- Crypto markets operate 24/7 but TWS might have different routing rules

### 4. Order Amount
- Production: $2,031.15 (real money)
- Paper: $10.00 (test amount)
- Minimum order size or validation rules might differ

### 5. Live vs Paper Routing
- Production uses live PAXOS exchange
- Paper might use simulated exchange that's more lenient
- SMART routing might work differently in simulation

---

## What This Means for Testing

### ❌ Cannot Rely On:
- Paper TWS regression tests alone
- Assuming Paper = Production behavior
- Contract validation in Paper as definitive

### ✅ Must Do:
1. **Test the FIX (PAXOS) in Paper first** (prove it works)
2. **Test in Production staging** (if available)
3. **Deploy to Production with CLOSE monitoring**
4. **Watch the first live run very carefully**
5. **Have rollback plan ready**

---

## Testing Strategy

### Stage 1: Verify Fix in Paper
```bash
# Test with PAXOS (the fix)
mvn -Dtest=TestCryptoOrderRegression#testBTCOrderWithPAXOS_ShouldGetStatus test

Expected: ✅ Status updates received
```

### Stage 2: Production Staging Test (Recommended)
```bash
# Deploy to staging environment (if available)
./local/deploy_dstrader.sh stage

# Place small test order with PAXOS
# Monitor: ssh dstrader "tail -f /var/log/dstrader/stage/daily_run.log"
```

### Stage 3: Production Deployment (CAUTIOUS)
```bash
# Deploy fix to production
./local/deploy_dstrader.sh prod

# First run: Monitor LIVE
ssh dstrader "tail -f /var/log/dstrader/prod/daily_run.log | grep -i 'btc\|eth\|crypto'"

# Check for:
# - "✓ Crypto order validated: BTC on PAXOS"  (validation)
# - "OrderStatus. Id: X, Status: PreSubmitted" (status received)
# - "OrderStatus. Id: X, Status: Filled"       (execution)
```

### Stage 4: Verification Next Day
```bash
# Run reconciliation
./dstrader/scheduler/reconcile_orders.sh

# Check positions match expected
```

---

## Monitoring Checklist for First Production Run

**Before Run:**
- [ ] Backup current StockInfo.java
- [ ] Deploy fix (SMART → PAXOS)
- [ ] Verify validation code is active
- [ ] Have rollback ready
- [ ] Set up live log monitoring

**During Run (Live Monitoring Required!):**
- [ ] Watch for "Crypto order validated: BTC on PAXOS" message
- [ ] Watch for order status updates within 30 seconds
- [ ] Check error logs for any rejections
- [ ] Verify no "NO STATUS" errors

**After Run:**
- [ ] Check all crypto orders got status updates
- [ ] Verify positions changed as expected
- [ ] Review complete log file
- [ ] Document any issues
- [ ] Schedule next-day reconciliation check

---

## Rollback Plan

If production deployment fails:

```bash
# 1. Revert StockInfo.java
git checkout HEAD~1 src/main/java/com/dotstar/dstrader/portfolio/model/StockInfo.java

# 2. Rebuild
mvn clean package -DskipTests

# 3. Redeploy
./local/deploy_dstrader.sh prod

# 4. Manual intervention
# - Cancel any pending crypto orders in TWS
# - Manually execute missed orders if needed
# - Document failure for analysis
```

---

## Questions to Answer

1. **TWS Version Check:**
   - What version is running in production?
   - What version is in paper?
   - Are there known differences in crypto handling?

2. **Account Settings:**
   - Does production account have PAXOS permissions?
   - Are there any special crypto settings?
   - Contact IB support if unclear

3. **Historical Data:**
   - Have crypto orders worked before with SMART?
   - When did they start failing?
   - Was there a TWS version update around that time?

4. **Environment Differences:**
   - Is production using IB Gateway vs TWS?
   - Different API versions?
   - Different configuration files?

---

## Action Items

**Immediate:**
- [ ] Document production TWS version
- [ ] Check production account crypto permissions
- [ ] Review historical logs for when crypto last worked

**Before Production Deploy:**
- [ ] Test PAXOS fix thoroughly in staging
- [ ] Prepare detailed monitoring plan
- [ ] Set up real-time alerts
- [ ] Have rollback procedure ready

**After Production Deploy:**
- [ ] Watch first run live (don't walk away!)
- [ ] Document all observations
- [ ] Compare behavior to Paper
- [ ] Update this document with findings

---

## Related Files

- Production incident: `CRYPTO_ORDER_ISSUE_RESEARCH.md`
- Implementation plan: `CRYPTO_ORDER_FIX_PLAN_FINAL.md`
- Regression tests: `TestCryptoOrderRegression.java`

---

## Status

- **Finding Date:** 2026-01-17
- **Status:** UNRESOLVED - Discrepancy documented but not explained
- **Risk Level:** HIGH - Cannot trust Paper testing alone
- **Mitigation:** Deploy with extreme caution, monitor first production run live
