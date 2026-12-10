---
cwd: ..
shell: bash
---

# 02 Staying free

Checked on: 2026-12-10. The free allowance, the seven quota statements, the console path to quota policies and Oracle's refusal message are as recorded on a working Pay As You Go account between 2026-12-03 and 2026-12-09. The budget and alert, and the way to test the guard, were written from general knowledge and not walked through; each such place says "check this". Not yet walked through by a newcomer.

- **You need:** chapter 01 done: an Oracle account and your VM.
- **You get:** a quota policy that makes Oracle refuse any VM or disk above the free allowance, and a budget that mails you if money is spent anyway.
- **Time:** 15 minutes.
- **Where:** the Oracle web console.

## What "Always Free" covers here

Oracle's Always Free allowance, for what this playbook uses, as it stood on 2026-12-09:

- **ARM compute (Ampere A1):** 3,000 OCPU-hours and 18,000 GB-hours of memory a month. An OCPU-hour is one OCPU running for one hour. That is about 4 OCPU and 24 GB running all month. A 31-day month at 4 OCPU / 24 GB is 2,976 OCPU-hours and 17,856 GB-hours, so a VM of that size uses the whole allowance and leaves no room for a second ARM VM, however small, without a bill.
- **Block storage:** 200 GB in total, for boot volumes and extra disks together. A 100 GB boot volume is half of it.

Oracle changes its offer from time to time. Compare these numbers with Oracle's own page before you go on: https://www.oracle.com/cloud/free/ and https://docs.oracle.com/iaas/Content/FreeTier/freetier_topic-Always_Free_Resources.htm. If they differ, use Oracle's numbers in the statements of step 1.

## Why a guard

On a free account (Free Tier), Oracle does not bill you. On a Pay As You Go account, which you may have moved to in chapter 01, the free allowance still applies, but anything above it is billed to your card, at once and without asking. One wrong click (a bigger shape, a second VM, a larger disk) is enough. A **quota policy** is a rule in your account that sets a ceiling on what may exist; Oracle refuses any launch or resize that would go over it. Set the ceiling to the free allowance, and the mistake becomes an error message instead of a bill.

On a free account the guard does no harm, and it is already in place if you upgrade later. (Whether the quota policy page is open to Free Tier accounts was not checked; it was used on a Pay As You Go account. That a free account is never billed is general knowledge: check it on https://www.oracle.com/cloud/free/faq/.)

## 1. Console step: create the quota policy

1. In the console menu, open **Governance & Administration → Tenancy Management → Quota policies**.
2. At the left, choose the **root compartment**: the one named after your account (tenancy). A **compartment** is a folder for cloud resources; a policy in the root compartment covers the whole account.
3. Choose **Create quota policy**.
4. **Name:** `free-allowance-guard`. **Description:** `Keeps compute and block storage inside the Always Free allowance; do not raise above it.`
5. **Statements:** switch to the plain text editor (if the form offers a builder) and paste:

```text {"ignore":"true"}
zero compute-core quotas in tenancy
zero compute-memory quotas in tenancy
set compute-core quota standard-a1-core-count to 4 in tenancy
set compute-memory quota standard-a1-memory-count to 24 in tenancy
set compute-core quota standard-a1-core-regional-count to 4 in tenancy
set compute-memory quota standard-a1-memory-regional-count to 24 in tenancy
set block-storage quota total-storage-gb to 200 in tenancy
```

6. Create.

What each line does:

- The two `zero` lines set the ceiling of **every** compute shape, processor cores and memory, to zero. On their own they would forbid every VM.
- The four `set` lines then allow the ARM shape (A1) again, up to 4 OCPU and 24 GB of memory in total: the free allowance. Oracle counts A1 in two ways, per availability domain (`standard-a1-core-count`, `standard-a1-memory-count`) and per region (the two `-regional-count` lines), and the guard caps both. (That reading of the two counters is general knowledge; check it on https://docs.oracle.com/iaas/Content/Quotas/Concepts/resourcequotas.htm.)
- The last line caps all block storage (boot volumes and extra disks) at 200 GB.

Your VM from chapter 01 fits under these numbers, so it keeps running. Do not raise any of them: above them, usage is billed.

The `zero` lines also block the small AMD shapes that Oracle offers on the free allowance as well. That is on purpose: the guard allows exactly one kind of VM. If you want the AMD ones too, you have to add `set` lines for them yourself; check their names and limits on the pages above.

## 2. Verify: see that the guard works

On a working account the guard did its job: its VM could only be resized above the old ceiling after the quota policy had been raised. Oracle answers a launch or a resize above the ceiling with

```text {"ignore":"true"}
API Error: the following compartment quotas were exceeded
```

followed by the name of the quota. To see it yourself without spending anything, start something the guard must refuse and stop at the error:

1. Open **Compute → Instances → Create instance**, keep the Ubuntu image, choose a shape that is not A1 (for example a small AMD or Intel shape under **Change shape**), and choose **Create**.
2. **Expect:** the form shows the error above and no instance is created.
3. **If not:** the instance was created, so the guard is not working. **Terminate it at once** (its page → **Terminate**, with the boot volume), then open the quota policy, check that it is in the root compartment and that all seven lines are there exactly as above. A few minutes of a small VM cost a few cents at most.

This test was written from general knowledge, not walked through; check how quotas are enforced on https://docs.oracle.com/iaas/Content/Quotas/Concepts/resourcequotas.htm.

## 3. Console step: a budget with an alert e-mail

The quota policy only covers compute and block storage. A **budget** is a second line of defence: it watches the money spent in the whole account and mails you when it passes an amount you choose. It does not stop anything; it only tells you.

1. Open **Billing & Cost Management → Budgets** and choose **Create budget**.
2. **Target:** the root compartment. **Schedule:** monthly. **Amount:** the smallest your currency allows, for example `1`.
3. **Alert rule:** on **actual** spend, when it goes above a small share of the amount (for example 1 percent). **E-mail:** your own address (for example `you@example.com`, the same as `ACCESS_EMAIL` in `my.env` if you like).
4. Create.

Also look at **Billing & Cost Management → Cost analysis** once a month until the bill has been zero twice in a row.

This whole step is general knowledge of Oracle's console and was not walked through. Check it on https://docs.oracle.com/iaas/Content/Billing/Concepts/budgetsoverview.htm.

## What the guard does not cover

- Only compute (cores and memory) and block storage are capped. Every other service is not limited by these seven statements: object storage, databases, load balancers, outgoing network traffic above the free amount, and anything else. This playbook uses none of them; if you try one, read its free limits first.
- It does not change what your VM does inside. A VM that runs all month at the full size is still inside the allowance; that is what the numbers are for.
- The budget e-mail arrives after money has been spent, not before.

## Undo

On **Governance & Administration → Tenancy Management → Quota policies**, open `free-allowance-guard` and delete it. Delete the budget on **Billing & Cost Management → Budgets**.

Think twice before deleting the policy on a Pay As You Go account: without it, nothing stops a launch or a resize that is billed. If you need a different size, change the numbers in the statements instead, and keep them inside the free allowance.

## Next

`playbook/03-first-login-baseline.md`: updates, swap, time zone and packages on the VM.
