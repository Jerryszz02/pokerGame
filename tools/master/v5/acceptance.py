"""Prospective M5 statistics. No blind data loader, generator or match command."""
from fractions import Fraction
from math import ceil, sqrt, isfinite, lgamma, pi, log
from statistics import NormalDist, variance, mean
import json

from lab import DOC, atomic

# Label, equally weighted cells, target precision, point floor, bound floor,
# and requirement for both batch estimates to be strictly positive.
TESTS = [
    ("seat-C4",40,20,40,0,True), ("table-C4",6,10,20,0,True),
    ("seat-M2",40,20,0,0,False), ("CD-C4",20,20,0,0,False),
    ("equal-C4",40,20,0,0,False), ("heads-up-C4",2,10,0,-10,False),
    ("free-C4",1,2,None,-3,False), ("night-C4",1,2,None,-3,False),
    ("seat-R9",40,10,20,0,True), ("table-R9",6,5,10,0,True),
    ("multi-R9",32,10,0,0,False), ("equal-R9",40,10,0,0,False),
    ("CD-R9",20,10,0,0,False), ("F-S",40,5,10,0,True),
    ("A-absolute",10,40,0,0,False), ("B-absolute",10,40,0,0,False),
    ("C-absolute",10,40,0,0,False), ("D-absolute",10,40,0,0,False),
    ("heads-up-R9",2,10,0,-10,False),
]


def correction(r):
    if not isinstance(r,int) or r<1:
        raise ValueError("Unverified round")
    alpha = Fraction(1,20*r*(r+1)*len(TESTS))
    return float(alpha), max(100000,ceil(500/alpha))


def size(test, variances, r=2):
    k,e = TESTS[test-1][1:3]
    if len(variances)!=k or any(v<0 or not isfinite(v) for v in variances) or sum(variances)<=0:
        raise ValueError("Incomplete or degenerate pilot")
    z = NormalDist().inv_cdf(1-correction(r)[0])
    return max(30,ceil(z*z*mean(variances)/(2*k*e*e)))


def critical_t(df, alpha):
    """Invert the Student tail for the registered n>=30 group designs."""
    import numpy as np
    if df<29 or not 1e-12<=alpha<.5:
        raise ValueError("Unsupported Student tail")
    # Beyond 32 the residual tail is < 1e-22 even at df=29.
    # Simpson integration avoids fitting an extreme quantile to random draws.
    grid = np.linspace(0,1,8193)
    norm = lgamma((df+1)/2)-lgamma(df/2)-log(df*pi)/2
    left,right = 0.,32.
    for _ in range(44):
        t = (left+right)/2
        x = t+grid*(32-t)
        f = np.exp(norm-(df+1)/2*np.log1p(x*x/df))
        tail = (f[0]+f[-1]+4*f[1:-1:2].sum()+2*f[2:-1:2].sum())*(32-t)/24576
        if tail>alpha:
            left = t
        else:
            right = t
    return right


def interval(matrices, expected, count, r=2, seed=188353):
    """One observation is one paired rotation or full match group."""
    import numpy as np
    if len(matrices)!=2 or not expected or count<30 or any(set(m)!=set(expected) for m in matrices):
        raise ValueError("Missing design cells")
    alpha,draws = correction(r)
    rng = np.random.default_rng(seed)
    result = np.zeros(draws)
    terms = []
    batches = []
    for matrix in matrices:
        cells = []
        for key in sorted(expected):
            v = np.asarray(matrix[key],dtype=float)
            if v.shape!=(count,) or not np.isfinite(v).all():
                raise ValueError("Unbalanced or non-finite rotation")
            cells.append(float(v.mean()))
            terms.append(float(v.var(ddof=1))/count)
            step = max(1,1_000_000//count)
            for first in range(0,draws,step):
                n = min(step,draws-first)
                result[first:first+n] += v[rng.integers(count,size=(n,count))].mean(axis=1)
        batches.append(mean(cells))
    if min(terms)<=0 or not isfinite(sum(terms)):
        raise ValueError("Degenerate stratum needs review")
    result /= len(terms)
    lo,l95,h95 = np.quantile(result,[alpha,.025,.975],method="inverted_cdf")
    # The minimum stratum df is conservative relative to Welch pooling.
    critical = critical_t(count-1,alpha)
    t_lower = mean(batches)-float(critical)*sqrt(sum(terms))/len(terms)
    return dict(alpha=alpha,draws=draws,mean=mean(batches),batches=batches,
                ci95=[float(l95),float(h95)],bootstrap=float(lo),t=t_lower,lower=min(float(lo),t_lower))


def test_passes(number, record, sections):
    label,k,_,point,lower,both = TESTS[number-1]
    if not record or len(record.get("batches",[]))!=2 or record["lower"]<=lower or not all(
            isfinite(x) for x in [record["mean"],record["lower"],*record["batches"]]):
        return False
    if point is not None and (record["mean"]<=0 if point==0 else record["mean"]<point):
        return False
    if both and min(record["batches"])<=0:
        return False
    if number in (4,13) and not all(sections.get(x,0)>0 for x in ("C","D")):
        return False
    if number==11 and sections.get("4p-50",0)<=0:
        return False
    return True


def preregister():
    alpha,draws = correction(2)
    names = ("label","cells","precision","minimum","strict_lower","both_positive")
    gates = [dict(id=i,**dict(zip(names,row)),status="unmeasured",prefix=None)
             for i,row in enumerate(TESTS,1)]
    return dict(status="sealed, design only",round_assumption=2,round_verified=False,
                alpha=alpha,draws=draws,tests=gates,authorization=False,
                extra=dict(C4_positive=["heads-up","multi","4p-50","50BB","100BB"],
                    leave_one_family_out_positive=["C4","R9"],table_positive_by_fixed_source=True,
                    positive_table_cells_minimum=4,search_effect="development F-T only"),
                controls=dict(C4=[600,32,4],R9=[1200,73,4],M2=[1200,13,4],equal_ms=900),
                families=dict(A="original medium and hard, all five styles",B="seen pinned archives",
                    C=None,D=None),candidate=None,blind_inputs=None,
                prerequisites=["all development gates and independent confirmation",
                    "verify round ledger and independent C, lock D and weights",
                    "lock all sample prefixes, binaries and action budgets",
                    "measure complete cost including 20% reserve and obtain separate authorization",
                    "validate both sealed batches before any score is released"])


def synthetic():
    import numpy as np
    alpha,draws = correction(2)
    if draws!=1_140_000 or abs(alpha-0.05/114)>1e-15:
        raise ValueError("Correction")
    rng = np.random.default_rng(473663)
    rows = []
    for i,(_,k,e,*_) in enumerate(TESTS,1):
        # Gaussian pairs at known group scale. Independent Monte Carlo check
        # of the sizing rule, with a separate end-to-end bootstrap smoke test.
        sd = 20 if i in (7,8) else 1200
        n = size(i,[sd**2]*k)
        sigma = sd/sqrt(2*k*n)
        z = NormalDist().inv_cdf(1-alpha)
        err = rng.normal(0,sigma,size=100000)
        rows.append(dict(test=i,n=n,half_width=z*sigma,
            coverage=float(np.mean(err<=z*sigma)),power_at_twice_precision=float(np.mean(err+2*e>z*sigma))))
    pilot = [{f"s{j}":rng.normal(0,100,30) for j in range(2)} for _ in range(2)]
    example = interval(pilot,["s0","s1"],30)
    for invalid in [[{},{}],[{"s0":[0]*30,"s1":[0]*30}]*2]:
        try:
            interval(invalid,["s0","s1"],30)
        except ValueError:
            continue
        raise ValueError("Invalid evidence accepted")
    if abs(critical_t(29,.025)-2.045229642)>1e-7:
        raise ValueError("Student critical value")
    return dict(simulated=True,normal_trials=100000,planning=rows,paired_example=example)


if __name__=="__main__":
    from lab import queue
    with queue():
        atomic(DOC/"prospective.json",preregister())
        atomic(DOC/"synthetic.json",synthetic())
