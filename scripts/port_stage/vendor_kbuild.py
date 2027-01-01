"""Generate the Kbuild fragments requested by the 7.3.11 build scripts.

Adapted from scripts/vendor_kbuild.py at 788b5cd^, with the builders supplying
module order and the roots of the separate media and vendor trees.
"""
import json
import os
import re
import sys

MODS, TREE, group, builder = sys.argv[1:]
prefix = "$(" + group.upper() + "_TREE)"
media = ("dsp-kernel", "mm-drivers", "synx-kernel", "securemsm-kernel", "mmrm-driver")


def include_dir(rel):
	rel = os.path.normpath(rel)
	if any(rel.startswith("vendor/qcom/opensource/" + name + "/") for name in media):
		return "$(MEDIA_SRC)/" + rel
	return prefix + "/" + rel


d = json.load(open(MODS))
mods = d["modules"]
headers = d["headers"]


def norm(n):
	n = os.path.basename(n)
	if n.endswith(".ko"):
		n = n[:-3]
	return n.replace("-", "_")



# Bazel twins of modules the stock phone has under another name (OnePlus built those from the
# Makefiles next to the same sources): built, or taken as built, under the stock name, so no two
# modules export the same symbols
ALIAS = {"oplus_bsp_dft_olc": "olc", "oplus_bsp_dft_kernel_fb": "kernel_fb"}
for m in mods:
	if norm(m["out"]) in ALIAS:
		m["out"] = ALIAS[norm(m["out"])] + ".ko"

# OnePlus modules not built because the kernel has what they are for: out of the plan, and out of
# the dependencies of the modules that name them. oplus_bsp_zsmalloc is 6.6's mm/zsmalloc.c with its
# functions renamed; hybridswap's zram uses the kernel's own zsmalloc (scripts/oplus_fix.py)
REPLACED = {"oplus_bsp_zsmalloc"}
gone = {"%s:%s" % (m["package"], m["name"]) for m in mods if norm(m["out"]) in REPLACED}
mods = [m for m in mods if norm(m["out"]) not in REPLACED]
for m in mods:
	m["deps"] = [x for x in m["deps"] if x not in gone]

by_label = {"%s:%s" % (m["package"], m["name"]): m for m in mods}
by_out = {(m["package"], norm(m["out"])): m for m in mods}


def exported_includes(m, seen=None):
	"""the include directories a module gives itself and its dependents (tree-relative)."""
	seen = seen if seen is not None else set()
	key = "%s:%s" % (m["package"], m["name"])
	if key in seen:
		return []
	seen.add(key)
	out = [include_dir(os.path.join(m["package"], i))
		for i in m["includes"] + m["linux_includes"]]
	for dep in m["deps"] + m["hdrs"]:
		if dep in headers:
			out += header_includes(dep, seen)
		elif dep in by_label:
			out += exported_includes(by_label[dep], seen)
	return out


def header_includes(label, seen):
	"""a header target's directories, and those of the header targets it gathers."""
	if label in seen or label not in headers:
		return []
	seen.add(label)
	h = headers[label]
	out = [include_dir(i) for i in h["includes"] + h["linux_includes"]]
	for t in h.get("targets", []):
		out += header_includes(t, seen)
	return out


# The vendor patch provides its own thermal drivers. Late SoC uses plain C files.
specs = re.findall(r'"[^"|\n]+\|bzl\|([^|]+)\|([^|]+)\|', open(builder).read())
if not specs:
	sys.exit(f"No module definitions in {builder}")
for base, package in specs:
	if package in ("late_soc", "vendor/oplus/kernel/cpu/thermal"):
		continue
	m = by_out.get((package, base))
	if not m:
		sys.exit(f"No sun_perf Bazel definition for {package}/{base}")
	pkgdir = os.path.join(TREE, m["package"])
	objs = []
	for s in m["srcs"]:
		if s.endswith(".c") or s.endswith(".S"):
			objs.append(s[:-2] + ".o")
	flags = ["-I$(src)"] + ["-I" + i for i in exported_includes(m)]
	for dfn in m["local_defines"]:
		# trace headers' directories handed in as defines, relative to the kernel's include/trace in
		# Qualcomm's layout (GSI_TRACE_INCLUDE_PATH=../../../../vendor/qcom/...): relative to the tree
		tm = re.match(r"(\w*TRACE_INCLUDE_PATH)=(.*)$", dfn)
		if tm and "vendor/" in tm.group(2):
			dfn = "%s=%s" % (tm.group(1), os.path.join(prefix, tm.group(2)[tm.group(2).index("vendor/"):]))
		flags.append("-D" + dfn)
	# a ddk_module sees the configuration of the modules it depends on, as Kleaf passes it down
	# (Wi-Fi gets dataipa's CONFIG_IPA3 through its dep on ipam; without it qcacld took IPA's stubs)
	opts, seen, todo = {}, set(), [x for x in m["deps"] if x in by_label]
	while todo:
		d = todo.pop()
		if d in seen:
			continue
		seen.add(d)
		for opt, val in by_label[d]["defconfig_options"]:
			opts.setdefault(opt, val)
		todo += [x for x in by_label[d]["deps"] if x in by_label]
	opts.update(dict(m["defconfig_options"]))
	for opt, val in opts.items():
		if val == "y":
			flags.append("-D%s=1" % opt)
		elif val == "m":
			flags.append("-D%s_MODULE=1" % opt)
		elif val not in ("n", ""):
			flags.append("-D%s=%s" % (opt, val if val.lstrip("-").isdigit() or val.startswith("0x")
				else '\\"%s\\"' % val))
	# Bazel's $(location ...) means nothing to make: such a copt goes, with the -include/-I before it
	# (camera's generated banner header: its source has defaults when it is not there)
	copts = [c for c in m["copts"] if isinstance(c, str)]
	for i, c in enumerate(copts):
		if "$(location" in c:
			copts[i] = None
			if i and copts[i - 1] in ("-include", "-I", "-isystem", "-iquote"):
				copts[i - 1] = None
	flags += [c.replace("$(PORT_TREE)", prefix) for c in copts if c is not None]
	if any(re.search(r"(?:^|-I|=)/", flag) for flag in flags):
		sys.exit(f"Absolute path in {package}/Kbuild.{base}")
	with open(os.path.join(pkgdir, "Kbuild.%s" % base), "w") as k:
		k.write("# from %s:%s (OnePlus' Bazel definition)\n" % (m["package"], m["name"]))
		k.write("obj-m += %s.o\n" % base)
		if objs != [base + ".o"]:
			k.write("%s-y := %s\n" % (base, " ".join(objs)))
		k.write("ccflags-y += %s\n" % " ".join(flags))
	with open(os.path.join(pkgdir, "Kbuild"), "w") as k:
		k.write("# OPMOD=<module> picks the module (port_stage/vendor_kbuild.py)\ninclude $(src)/Kbuild.$(OPMOD)\n")
