package com.ihealthpharm.sales.dao;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.stereotype.Repository;

import com.ihealthpharm.sales.model.DdaDispensingModel;

@Repository
public interface DdaDispensingRepository extends JpaRepository<DdaDispensingModel, Integer> {

	DdaDispensingModel findByBillId(Integer billId);

}
