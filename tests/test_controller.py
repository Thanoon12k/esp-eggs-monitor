"""Host tests exercise actual control functions extracted from firmware, without hardware."""
import ast
import pathlib
import unittest

source = pathlib.Path(__file__).resolve().parents[1] / 'firmware' / 'main.py'
tree=ast.parse(source.read_text())
class Clock:
    def ticks_ms(self): return 1000
    def ticks_diff(self, a,b): return a-b
class Config: MAX_TEMP=39.5
class BadSensor:
    def measure(self): raise OSError('disconnected')
def harness():
    ns=dict(config=Config(),time=Clock(),last_switch=900, lamp_pin='lamp',fan_pin='fan',
            state={'ok':True,'t':37.5,'h':52,'lamp':True,'fan':True},
            cfg={'lamp':'on','fan':'on','t_target':37.5},fails=0,sensor=BadSensor())
    writes={}
    ns['relay']=lambda pin,on:writes.update({pin:on})
    funcs=[n for n in tree.body if isinstance(n,ast.FunctionDef) and n.name in ('read_sensor','control','valid_writer')]
    exec(compile(ast.Module(body=funcs,type_ignores=[]),str(source),'exec'),ns)
    return ns,writes

class Safety(unittest.TestCase):
    def test_sensor_failed_turns_off_manual_without_delay(self):
        n,w=harness(); n['read_sensor'](); n['control']()
        self.assertFalse(n['state']['ok']); self.assertFalse(w['lamp'])
    def test_invalid_sample_turns_off(self):
        class BadValue:
            def measure(self): pass
            def temperature(self): return float('nan')
            def humidity(self): return 50
        n,w=harness(); n['sensor']=BadValue(); n['read_sensor'](); n['control']()
        self.assertFalse(n['state']['ok']); self.assertFalse(w['lamp'])
    def test_overtemp_turns_off_without_delay(self):
        n,w=harness(); n['state']['t']=39.5; n['control']()
        self.assertFalse(w['lamp']); self.assertTrue(w['fan'])
    def test_reject_legacy_writer(self):
        n,_=harness(); self.assertFalse(n['valid_writer']('a'*32)); self.assertTrue(n['valid_writer']('a'*64))
    def test_no_legacy_lan_endpoint(self):
        s=source.read_text()
        self.assertNotIn('start_server',s)
        self.assertNotIn('SETUP_AP_PASSWORD',s)
        self.assertNotIn('/api/state',s)
if __name__=='__main__': unittest.main()
