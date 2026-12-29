"""Statistical rules for the 19 registered outcomes. No opponent loader."""
import math
from statistics import NormalDist, mean, variance

ROUND = 2
PRECISION = (20,10,20,20,20,10,.02,.02,10,5,10,10,10,5,40,40,40,40,10)
THRESHOLD = {1:40,2:20,9:20,10:10,14:10}
LOWER = {6:-10,7:-.03,8:-.03,19:-10}
TWO_BATCHES = {1,2,9,10,14}
FAMILIES = 'ABCD'
MAIN = {f'{s}p-{d}-{family}' for s in range(2,7) for d in [50,100] for family in FAMILIES}
TABLE = {f'{p}-{s}' for p in ('medium','hard') for s in ('Rock','Balanced','CallingStation')}


def alpha(r=ROUND):
    if r<2 or int(r)!=r:
        raise ValueError('The initial round was consumed by M2')
    return .05/(r*(r+1)*len(PRECISION))


def cells(index):
    if index not in range(1,20):
        raise ValueError('Bad endpoint')
    if index in (2,10):
        return TABLE
    if index in (6,19):
        return {'2p-50-duel','2p-100-duel'}
    if index in (7,8):
        return {'4p-50-free' if index==7 else '4p-50-night'}
    if index in (4,13):
        return {k for k in MAIN if k[-1] in 'CD'}
    if index==11:
        return {k for k in MAIN if not k.startswith('2p-')}
    if index in range(15,19):
        return {k for k in MAIN if k[-1]==FAMILIES[index-15]}
    return MAIN


def requested(index, pilot, r=ROUND):
    if set(pilot)!=cells(index) or min(map(len,pilot.values()))<2:
        raise ValueError('Incomplete planning data')
    sigma2 = mean(variance(xs) for xs in pilot.values())
    if not math.isfinite(sigma2) or sigma2<=0:
        raise ValueError('Investigate zero or invalid variance')
    z = NormalDist().inv_cdf(1-alpha(r))
    return max(30,math.ceil(z*z*sigma2/(2*len(pilot)*PRECISION[index-1]**2)))


def t_critical(df, tail):
    """Invert the Student density by quadrature, rounding the upper bracket up."""
    import numpy as np
    if df<29 or not 0<tail<.5:
        raise ValueError('Insufficient degrees of freedom or invalid tail')
    x,w = np.polynomial.legendre.leggauss(96)
    log_k = math.lgamma((df+1)/2)-math.lgamma(df/2)-.5*math.log(df*math.pi)
    def cdf(t):
        samples = t*(x+1)/2
        density = np.exp(log_k-.5*(df+1)*np.log1p(samples**2/df))
        return .5+float(np.dot(w,density))*t/2
    lo,hi = 0.,12.
    if cdf(hi)<1-tail:
        raise ValueError('Unsupported tail')
    for _ in range(50):
        mid = (lo+hi)/2
        if cdf(mid)<1-tail:
            lo = mid
        else:
            hi = mid
    return hi+1e-8


def estimate(index, batches, count, seed, r=ROUND):
    """Only paired whole rotations or whole rotated matches, never individual hands."""
    import numpy as np
    if len(batches)!=2 or count<30 or any(set(batch)!=cells(index) for batch in batches):
        raise ValueError('Missing registered cells or batches')
    tail = alpha(r)
    draws = max(100000,math.ceil(500/tail))
    total = np.zeros(draws)
    rng = np.random.default_rng(seed)
    observed = []
    variances = []
    cell_means = {}
    for batch in batches:
        means = []
        for k,x in sorted(batch.items()):
            data = np.asarray(x,dtype=float)
            if data.shape!=(count,) or not np.isfinite(data).all():
                raise ValueError('Wrong prefix or invalid score')
            if index in (7,8) and np.max(abs(data))>1:
                raise ValueError('Expected a probability difference')
            means.append(float(data.mean()))
            cell_means[k] = cell_means.get(k,0.0)+means[-1]/2
            variances.append(float(data.var(ddof=1))/count)
            step = max(1,500000//count)
            for off in range(0,draws,step):
                n = min(step,draws-off)
                total[off:off+n] += data[rng.integers(count,size=(n,count))].mean(axis=1)
        observed.append(mean(means))
    total /= len(variances)
    if min(variances)<=0 or total.std()==0:
        raise ValueError('Investigate degenerate strata')
    df = sum(variances)**2/sum(v*v/(count-1) for v in variances)
    guard = mean(observed)-t_critical(max(df,count-1),tail)*math.sqrt(sum(variances))/len(variances)
    lower,left,right = np.quantile(total,[tail,.025,.975],method='inverted_cdf').tolist()
    return dict(batches=observed,mean=mean(observed),lower=min(guard,lower),ci95=[left,right],
                cells=cell_means,alpha=tail,draws=draws,guard=guard,bootstrap=lower)


def average(d, pred):
    return mean(v for k,v in d.items() if pred(k))


def check(index, result):
    if set(result['cells'])!=cells(index) or not result['lower']>LOWER.get(index,0):
        return False
    if index in TWO_BATCHES and min(result['batches'])<=0:
        return False
    if index in THRESHOLD and result['mean']<THRESHOLD[index]:
        return False
    if index not in (7,8) and not result['mean']>0:
        return False
    if index in (4,13):
        return all(average(result['cells'],lambda k:k[-1]==letter)>0 for letter in 'CD')
    if index==11:
        return average(result['cells'],lambda k:k.startswith('4p-50-'))>0
    return True


def directions(results):
    if set(results)!=set(range(1,20)):
        raise ValueError('Need all 19 endpoints')
    c4 = results[1]['cells']
    tests = [lambda k:k.startswith('2p-'),lambda k:not k.startswith('2p-'),
             lambda k:k.startswith('4p-50-'),lambda k:'-50-' in k,lambda k:'-100-' in k]
    if not all(average(c4,test)>0 for test in tests):
        return False
    for index in (1,9):
        if not all(average(results[index]['cells'],lambda k:k[-1]!=f)>0 for f in FAMILIES):
            return False
    for index in (2,10):
        table = results[index]['cells']
        if sum(x>0 for x in table.values())<4:
            return False
        if any(average(table,lambda k:k.startswith(level))<=0 for level in ['medium','hard']):
            return False
    return True


def fits(hours, remaining, completed):
    required = {'main','table','equal','duel_c4','duel_r9','free','night','challengers',
                'audit','stats','io','delivery'}
    if set(hours)!=required or any(not math.isfinite(v) or v<=0 for v in hours.values()):
        return False
    if completed<0 or remaining>720-completed:
        return False
    return sum(hours.values())*1.2<=remaining
