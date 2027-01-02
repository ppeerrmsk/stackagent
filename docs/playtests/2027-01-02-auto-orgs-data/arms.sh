D="den,bare"
for a in "B0|" "B1|auto,$D" "B2|auto,merge,one,men=1,$D" "B3|auto,$D,raid=3" "B4|auto,merge,one,men=1,$D,raid=3" "B5|auto,$D,keep=1" "B6|auto,$D,slow=1,cap=99"; do bash late.sh "${a%%|*}" "${a#*|}" 128; done
A="auto,merge,one,men=1,den,bare,front"
for a in "G0|$A" "G1|$A,raid=3" "G2|$A,hit=60" "G3|$A,pay=0.5" "G4|$A,hit=60,pay=0.5"; do PER=2 bash late2.sh "${a%%|*}" "${a#*|}" 64; done
A="auto,merge,one,men=1,den,bare,front"
for a in "H1|$A,hit=40" "H2|$A,hit=60,plus=4" "H3|$A,hit=60,scatter" "H4|$A,hit=60,away=0.5" "H5|$A,hit=40,scatter,away=0.3"; do PER=2 bash late2.sh "${a%%|*}" "${a#*|}" 64; done
