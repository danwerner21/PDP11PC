#!/usr/bin/perl
# Small MACRO-11 subset assembler and ROM image maker.
#   perl mkrom.pl boot.mac       -> boot.lst, U1-low.bin, U2-high.bin
# ROM address = bus address bits 13..1; U1 = low byte, U2 = high byte (28C64).
use strict; use warnings;
my $src=shift or die "usage: mkrom.pl file.mac\n"; my $norom=shift;
open my $f,'<',$src or die "$src: $!"; my @in=<$f>; close $f; s/[\r\n]+$// for @in;
my %R=(R0=>0,R1=>1,R2=>2,R3=>3,R4=>4,R5=>5,SP=>6,PC=>7);
my %two=(MOV=>1,CMP=>2,BIT=>3,BIC=>4,BIS=>5); my %one=(CLR=>050,COM=>051,INC=>052,DEC=>053,NEG=>054,ADC=>055,SBC=>056,TST=>057,ROR=>060,ROL=>061,ASR=>062,ASL=>063);
my %br=(BR=>0400,BNE=>01000,BEQ=>01400,BGE=>02000,BLT=>02400,BGT=>03000,BLE=>03400,BPL=>0100000,BMI=>0100400,BHI=>0101000,BLOS=>0101400,BVC=>0102000,BVS=>0102400,BCC=>0103000,BHIS=>0103000,BCS=>0103400,BLO=>0103400);
my %zero=(HALT=>0,WAIT=>1,RTI=>2,RESET=>5,NOP=>0240,SEC=>0261,CLC=>0241);
my (%sym,%mem,@lst,$dot,$pass,$glob);
sub term{ my $t=shift; return ord $1 if $t=~/^'(.)$/s; return $dot if $t eq '.'; return $1 if $t=~/^(\d+)\.$/; return oct $t if $t=~/^[0-7]+$/; $t=~/^<(.*)>$/ and return ex($1); my $k=$t=~/^\d+\$$/?"$glob:$t":uc $t; return $sym{$k} if defined $sym{$k}; return 0 if $pass==1; die "undefined symbol $t\n" }
sub ex{ my $e=shift; $e=~s/^\s+|\s+$//g; my $v=0; my $s=1; $e=~s/^\+//; while(length $e){ if($e=~s/^-//){$s=-1;next} if($e=~s/^\+//){$s=1;next} $e=~s/^('.|<[^>]*>|[\w.\$]+)//s or die "bad expression '$e'\n"; my $m=term($1); $m*=term($1) while $e=~s{^\*(<[^>]*>|[\w.\$]+)}{}s; $v+=$s*$m; $s=1 } return $v&0177777 }
sub opnd{ my($o,$at)=@_; $o=~s/^\s+|\s+$//g; my $u=uc $o; # returns (mode, extra words); $at = address of the extra word
 return ($R{$u}) if exists $R{$u}; my $d=$o=~s/^@//?010:0; $u=uc $o;
 return (010|$R{$u}) if $d && exists $R{$u}; return (027|$d,ex($1)) if $o=~/^#(.*)$/s;
 return ((020|$d)|$R{uc $1}) if $o=~/^\((\w\w)\)\+$/; return ((040|$d)|$R{uc $1}) if $o=~/^-\((\w\w)\)$/;
 return (010|$R{uc $1}) if !$d && $o=~/^\((\w\w)\)$/; return ((060|$d)|$R{uc $2},ex($1)) if $o=~/^(.*)\((\w\w)\)$/; return (067|$d,(ex($o)-$at-2)&0177777) }
sub ops{ my $s=shift; my @o; my $c=''; while(length $s){ if($s=~s/^('.)//s){$c.=$1} elsif($s=~s/^,//){push @o,$c;$c=''} else {$c.=substr $s,0,1,''} } push @o,$c; return @o }
sub enc{ my($op,$rest)=@_; $op=uc $op; return ($zero{$op}) if exists $zero{$op}; my @o=ops($rest);
 if(exists $br{$op}){ my $d=ex($o[0]); my $x=$d-$dot-2; $x=0 if $pass==1; die "branch out of range ($x)\n" if $x<-256||$x>254||$x&1; return $br{$op}|(($x/2)&0377) }
 if($op eq 'SOB'){ my $x=$dot+2-ex($o[1]); $x=0 if $pass==1; die "SOB out of range\n" if $x<0||$x>126; return 077000|$R{uc $o[0]}<<6|$x/2 }
 my $b=0; my $base=$op; if(!exists $two{$op}&&!exists $one{$op}&&$op=~/^(.*)B$/&&($two{$1}||$one{$1})){$b=0100000;$base=$1}
 if($two{$base}||$op eq 'ADD'||$op eq 'SUB'){ my @s=opnd($o[0],$dot+2); my @d=opnd($o[1],$dot+2+2*$#s); my $c=$op eq 'ADD'?060000:$op eq 'SUB'?0160000:$b|$two{$base}<<12; return ($c|$s[0]<<6|$d[0],@s[1..$#s],@d[1..$#d]) }
 if($one{$base}){ my @d=opnd($o[0],$dot+2); return ($b|$one{$base}<<6|$d[0],@d[1..$#d]) }
 if($op eq 'JMP'||$op eq 'SWAB'){ my @d=opnd($o[0],$dot+2); return (($op eq 'JMP'?0100:0300)|$d[0],@d[1..$#d]) }
 if($op eq 'JSR'||$op eq 'XOR'){ my @d=opnd($o[1],$dot+2); return (($op eq 'JSR'?04000:074000)|$R{uc $o[0]}<<6|$d[0],@d[1..$#d]) }
 return 0200|$R{uc $o[0]} if $op eq 'RTS'; die "unknown instruction $op\n" }
sub byte{ my $v=shift; if($pass==2){ die sprintf("overlap at %06o\n",$dot) if exists $mem{$dot}; $mem{$dot}=$v&255 } $dot++ }
for my $p (1,2){ $pass=$p; $dot=0; $glob=''; my $n=0; for my $line(@in){ $n++; my $st=$dot; my @w; eval { my $s=''; my $r=$line; my $q=''; # strip comment outside strings
  while(length $r){ if($q){ my $c=substr $r,0,1,''; $s.=$c; $q='' if $c eq $q } elsif($r=~s/^('.)//s){$s.=$1} elsif($r=~s/^"//){$q='"';$s.='"'} elsif($r=~/^;/){last} else {$s.=substr $r,0,1,''} }
  while($s=~s/^\s*([\w\$.]+)::?\s*//){ my $l=$1; if($l=~/^\d+\$$/){$l="$glob:$l"} else {$glob=$l=uc $l} die "label $l redefined\n" if $pass==1&&defined $sym{$l}; die "phase error at $l\n" if $pass==2&&$sym{$l}!=$dot; $sym{$l}=$dot }
  $s=~s/^\s+|\s+$//g; if($s eq ''){} elsif($s=~/^\.\s*=\s*(.*)$/){ $dot=ex($1); $st=$dot } elsif($s=~/^([\w\$]+)\s*=\s*(.*)$/){ $sym{uc $1}=ex($2) }
  else { my($op,$rest)=$s=~/^(\S+)\s*(.*)$/s; my $l=lc $op; if($l=~/^\.(title|asect|end|psect|enabl)/){} elsif($l eq '.even'){ byte(0) if $dot&1 }
   elsif($l eq '.word'){ for(ops($rest)){ my $v=ex($_); push @w,$v; byte($v);byte($v>>8) } } elsif($l eq '.byte'){ byte(ex($_)) for ops($rest) }
   elsif($l eq '.ascii'){ while($rest=~s/^\s*(?:<([^>]*)>|"([^"]*)")//){ if(defined $1){byte(ex($1))} else {byte(ord $_) for split //,$2} } die "bad .ascii\n" if $rest=~/\S/ }
   else { die "odd address\n" if $dot&1; @w=enc($op,$rest); for my $v(@w){byte($v);byte($v>>8)} } } }; die "$src:$n: $@   $line\n" if $@;
  push @lst,sprintf("%-7s %-21s %s",($dot!=$st||@w)?sprintf('%06o',$st):'',join(' ',map{sprintf'%06o',$_}@w),$line) if $pass==2 } }
if($norom){ my $o=oct $norom; print join(' ',map{sprintf'%06o',($mem{$o+2*$_}//0)|(($mem{$o+2*$_+1}//0)<<8)}0..63),"\n"; exit }
(my $base=$src)=~s/\.mac$//i; open my $l,'>',"$base.lst"; print $l "$_\n" for @lst; close $l;
my @lo=(255)x8192; my @hi=(255)x8192; for my $a(sort{$a<=>$b}keys %mem){ die sprintf("%06o is outside the ROM\n",$a) unless ($a>=0165000&&$a<0167000)||($a>=0173000&&$a<0174000); (($a&1)?\@hi:\@lo)->[($a&037776)>>1]=$mem{$a} }
(my $dir=$src)=~s/[^\/\\]*$//; for(['U1-low.bin',\@lo],['U2-high.bin',\@hi]){ open my $b,'>:raw',"$dir$_->[0]"; print $b pack('C*',@{$_->[1]}); close $b }
for(['P1END',0165000],['P2END',0173000],['P3END',0166000]){ my($e,$s)=@$_; next unless defined $sym{$e}; my $n=($sym{$e}-$s)/2; printf "page at %06o: %d of 256 words\n",$s,$n; die "page at ".sprintf('%06o',$s)." is too long\n" if $n>256 }
