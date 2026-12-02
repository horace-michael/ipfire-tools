#!/bin/bash
#################################################################################
# MIT License                                                                   #
#                                                                               #
# Copyright (c) 2026 H&M (https://github.com/horace-michael)                   #
#                                                                               #
# Permission is hereby granted, free of charge, to any person obtaining a copy  #
# of this software and associated documentation files (the "Software"), to deal #
# in the Software without restriction, including without limitation the rights  #
# to use, copy, modify, merge, publish, distribute, sublicense, and/or sell     #
# copies of the Software, and to permit persons to whom the Software is         #
# furnished to do so, subject to the following conditions:                      #
#                                                                               #
# The above copyright notice and this permission notice shall be included in all#
# copies or substantial portions of the Software.                               #
#                                                                               #
# THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR    #
# IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,      #
# FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE   #
# AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER        #
# LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, #
# OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE #
# SOFTWARE.                                                                     #
#################################################################################

 echo "ECDSA Certificate checks..."
if openssl x509 -checkend 86400 -noout -in /var/ipfire/intermediate/certs/`hostname`.ecdsa.cert.pem
then
  echo "ECDSA Certificate is good for another day!"
else
  echo "ECDSA Certificate has expired or will do so within 24 hours!"
  echo "(or ECDSA is invalid/not found)"
fi


 echo "RSA Certificate checks..."
if openssl x509 -checkend 86400 -noout -in /var/ipfire/intermediate/certs/`hostname`.rsa.cert.pem
then
  echo "RSA Certificate is good for another day!"
else
  echo "RSA Certificate has expired or will do so within 24 hours!"
  echo "(or RSA is invalid/not found)"
fi
